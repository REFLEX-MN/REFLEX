package mn.reflex.core.data.backend

import com.google.firebase.auth.FirebaseAuth
import java.io.IOException
import java.time.Instant
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.decodeFromJsonElement
import mn.reflex.core.common.IoDispatcher
import mn.reflex.core.domain.model.AppliedCoupon
import mn.reflex.core.domain.model.Coupon
import mn.reflex.core.domain.model.CouponClaimStatus
import mn.reflex.core.domain.model.CouponErrorCode
import mn.reflex.core.domain.model.CouponException
import mn.reflex.core.domain.model.CouponSignInRequiredException
import mn.reflex.core.domain.model.CouponType
import mn.reflex.core.domain.model.OrderQuote
import mn.reflex.core.domain.model.QPayCheckoutItemRequest
import mn.reflex.core.network.firebase.appCheckToken
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/** Coupon routes from backend #40. [CouponRepositoryImpl] is the only caller. */
interface CouponApi {
    /** `GET /v1/coupons`; claim status is filled only when [signedIn]. */
    suspend fun fetchCoupons(signedIn: Boolean): List<Coupon>

    /** `POST /v1/coupons/:id/claim`. */
    suspend fun claim(couponId: String): Coupon

    /** `POST /v1/orders/quote` without `couponIds`, so the server picks the best claimed ones. */
    suspend fun quote(items: List<QPayCheckoutItemRequest>, deliveryOption: String): OrderQuote
}

@Singleton
class CouponApiClient @Inject constructor(
    private val auth: FirebaseAuth,
    private val httpClient: OkHttpClient,
    private val backendEnvironment: BackendEnvironment,
    @IoDispatcher private val ioDispatcher: CoroutineDispatcher
) : CouponApi {

    override suspend fun fetchCoupons(signedIn: Boolean): List<Coupon> =
        CouponJson.decodeCoupons(send("GET", "/v1/coupons", body = null, signedIn = signedIn))

    override suspend fun claim(couponId: String): Coupon =
        CouponJson.decodeCoupon(send("POST", "/v1/coupons/$couponId/claim", body = null, signedIn = true))
            ?: throw IllegalStateException(CLAIM_FAILED)

    override suspend fun quote(items: List<QPayCheckoutItemRequest>, deliveryOption: String): OrderQuote =
        CouponJson.decodeQuote(
            send("POST", "/v1/orders/quote", CouponJson.quoteBody(items, deliveryOption), signedIn = true)
        )

    private suspend fun send(method: String, path: String, body: String?, signedIn: Boolean): String =
        withContext(ioDispatcher) {
            val first = execute(method, path, body, signedIn, forceRefresh = false)
            val response = if (signedIn && first.code in setOf(401, 403)) {
                execute(method, path, body, signedIn, forceRefresh = true)
            } else first
            if (response.code !in 200..299) throw CouponJson.error(response.code, response.body)
            response.body
        }

    private suspend fun execute(
        method: String,
        path: String,
        body: String?,
        signedIn: Boolean,
        forceRefresh: Boolean
    ): RawResponse {
        val baseUrl = backendEnvironment.baseUrl.ifBlank { throw IllegalStateException("Серверийн хаяг олдсонгүй") }
        val request = Request.Builder()
            .url("$baseUrl$path")
            .header("Accept", "application/json")
            .apply {
                if (signedIn) {
                    val token = auth.currentUser?.getIdToken(forceRefresh)?.await()?.token
                        ?.takeIf { it.isNotBlank() } ?: throw CouponSignInRequiredException()
                    header("Authorization", "Bearer $token")
                }
                runCatching { appCheckToken() }.getOrNull()?.takeIf { it.isNotBlank() }
                    ?.let { header("X-Firebase-AppCheck", it) }
                if (method == "POST" && path.endsWith("/claim")) header("Idempotency-Key", UUID.randomUUID().toString())
                when (method) {
                    "GET" -> get()
                    // No body means no content type: Fastify rejects an empty JSON body.
                    else -> post(body?.toRequestBody("application/json; charset=utf-8".toMediaType()) ?: ByteArray(0).toRequestBody(null))
                }
            }
            .build()
        try {
            httpClient.newCall(request).execute().use { response ->
                return RawResponse(response.code, response.body?.string().orEmpty())
            }
        } catch (error: IOException) {
            throw IOException("Сервертэй холбогдож чадсангүй", error)
        }
    }

    private class RawResponse(val code: Int, val body: String)

    private companion object {
        const val CLAIM_FAILED = "Купон авч чадсангүй. Дахин оролдоно уу."
    }
}

/** Wire shapes for the coupon routes. Every field past `type` is optional so thinner payloads decode. */
internal object CouponJson {
    private val json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
    }

    /** A coupon this app cannot read (say, a new type) is dropped instead of failing the list. */
    fun decodeCoupons(raw: String): List<Coupon> =
        json.parseToJsonElement(raw).let { it as? JsonArray ?: JsonArray(emptyList()) }
            .mapNotNull { element -> runCatching { json.decodeFromJsonElement<CouponDto>(element).toCoupon() }.getOrNull() }

    fun decodeCoupon(raw: String): Coupon? = runCatching { json.decodeFromString<CouponDto>(raw).toCoupon() }.getOrNull()

    fun decodeQuote(raw: String): OrderQuote = json.decodeFromString<QuoteDto>(raw).toQuote()

    /** Quote body. `couponIds` is left out so the server picks the best claimed coupons. */
    fun quoteBody(items: List<QPayCheckoutItemRequest>, deliveryOption: String): String =
        json.encodeToString(QuoteRequestDto(items, if (deliveryOption.equals("pickup", true)) "pickup" else "delivery"))

    fun error(statusCode: Int, raw: String): RuntimeException {
        val dto = runCatching { json.decodeFromString<ErrorDto>(raw) }.getOrNull()
        CouponErrorCode.fromRaw(dto?.code)?.let { return CouponException(it) }
        if (statusCode == 401) return CouponSignInRequiredException()
        return IllegalStateException(dto?.error?.takeIf { it.isNotBlank() } ?: "Купон авч чадсангүй. Дахин оролдоно уу.")
    }

    @Serializable
    private data class CouponDto(
        val id: String,
        val title: String = "",
        val type: String,
        val amount: Long = 0,
        val minSubtotal: Long = 0,
        val startsAt: String? = null,
        val endsAt: String? = null,
        val claimStatus: String? = null,
        val soldOut: Boolean = false
    ) {
        fun toCoupon(): Coupon? = CouponType.fromRaw(type)?.let { couponType ->
            Coupon(
                id = id,
                title = title,
                type = couponType,
                amount = amount,
                minSubtotal = minSubtotal,
                startsAtMillis = startsAt.toEpochMillisOrNull(),
                endsAtMillis = endsAt.toEpochMillisOrNull(),
                claimStatus = CouponClaimStatus.fromRaw(claimStatus),
                soldOut = soldOut
            )
        }
    }

    @Serializable
    private data class AppliedCouponDto(
        val couponId: String,
        val type: String,
        val title: String = "",
        val amount: Long = 0
    )

    @Serializable
    private data class QuoteDto(
        val subtotal: Long,
        val deliveryFee: Long,
        val discount: Long = 0,
        val total: Long,
        val appliedCoupons: List<AppliedCouponDto> = emptyList()
    ) {
        fun toQuote() = OrderQuote(
            subtotal = subtotal,
            deliveryFee = deliveryFee,
            discount = discount,
            total = total,
            appliedCoupons = appliedCoupons.mapNotNull { applied ->
                CouponType.fromRaw(applied.type)?.let { AppliedCoupon(applied.couponId, it, applied.title, applied.amount) }
            }
        )
    }

    @Serializable
    private data class QuoteRequestDto(
        val items: List<QPayCheckoutItemRequest>,
        val deliveryOption: String
    )

    @Serializable
    private data class ErrorDto(val error: String? = null, val code: String? = null)
}

internal fun String?.toEpochMillisOrNull(): Long? =
    this?.takeIf { it.isNotBlank() }?.let { raw -> runCatching { Instant.parse(raw).toEpochMilli() }.getOrNull() }
