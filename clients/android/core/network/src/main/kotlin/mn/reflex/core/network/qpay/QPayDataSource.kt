package mn.reflex.core.network.qpay

import com.google.firebase.auth.FirebaseAuth
import java.io.IOException
import java.nio.ByteBuffer
import java.security.MessageDigest
import java.util.Locale
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import mn.reflex.core.common.Constants
import mn.reflex.core.domain.model.CouponErrorCode
import mn.reflex.core.domain.model.CouponException
import mn.reflex.core.domain.model.QPayCheckoutItemRequest
import mn.reflex.core.domain.model.QPayCheckoutSession
import mn.reflex.core.domain.model.QPayCheckoutStatus
import mn.reflex.core.domain.model.QPayDeepLink
import mn.reflex.core.domain.model.QPayInvoice
import mn.reflex.core.domain.model.StructuredDeliveryAddress
import mn.reflex.core.network.BuildConfig
import mn.reflex.core.network.QaEnvironment
import mn.reflex.core.network.firebase.appCheckToken
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

@Serializable
internal data class BackendQPayCheckoutItemDto(
    val productId: String,
    val size: String,
    val quantity: Int,
    val color: String? = null
)

@Serializable
private data class BackendAddressDto(
    val id: String,
    val city: String,
    val district: String,
    val districtId: Int?,
    val khoroo: String,
    val horooId: Int?,
    val building: String,
    val apartment: String,
    val phone: String? = null,
    val notes: String? = null,
    val isDefault: Boolean = false,
    val formatted: String? = null
)

@Serializable
private data class BackendQPayCheckoutRequestDto(
    val items: List<BackendQPayCheckoutItemDto>,
    val deliveryOption: String,
    val deliveryAddress: BackendAddressDto? = null,
    val notes: String? = null,
    // Left out when null (explicitNulls = false), so a coupon-free checkout
    // sends the same bytes as before coupons.
    val couponIds: List<String>? = null
)

@Serializable
private data class BackendQPayDeepLinkDto(
    val name: String,
    val description: String? = null,
    val logo: String? = null,
    val link: String
)

@Serializable
private data class BackendPaymentSessionDto(
    val status: String? = null,
    val invoiceId: String? = null,
    val qrText: String? = null,
    val qrImage: String? = null,
    val deepLinks: List<BackendQPayDeepLinkDto> = emptyList(),
    val paidAmount: Long? = null
)

@Serializable
private data class BackendQPayOrderDto(
    val id: String,
    val subtotal: Long,
    val deliveryFee: Long,
    val total: Long,
    val status: String,
    val paymentStatus: String,
    val paymentSession: BackendPaymentSessionDto? = null
)

@Serializable
private data class BackendErrorDto(
    val error: String? = null,
    val code: String? = null,
    val details: JsonObject? = null
)

class OrderAlreadyPaidException : IllegalStateException()

class CheckoutRecoveryRequiredException(message: String) : IllegalStateException(message)

/** The customer's earlier QPay order turned out paid (backend #39). Open [orderId] instead of an error. */
class EarlierOrderPaidException(val orderId: String) :
    IllegalStateException("Таны өмнөх захиалгын төлбөр орсон байна.")

/** The backend is still closing an earlier invoice or another checkout. Retry shortly; the key stays. */
class CheckoutBusyException :
    IllegalStateException("Өмнөх төлбөрийг шалгаж байна. Хэдэн секундын дараа дахин оролдоно уу.")

@Singleton
class QPayDataSource @Inject constructor(
    private val auth: FirebaseAuth,
    private val httpClient: OkHttpClient
) {
    private val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
        explicitNulls = false
    }
    private val baseUrl = BuildConfig.REFLEX_BACKEND_BASE_URL.trim().removeSuffix("/")

    suspend fun createCheckoutSession(
        items: List<QPayCheckoutItemRequest>,
        deliveryOption: String,
        deliveryAddress: String,
        structuredDelivery: StructuredDeliveryAddress?,
        notes: String?,
        idempotencyKey: String,
        couponIds: List<String> = emptyList()
    ): QPayCheckoutSession {
        val option = normalizeDeliveryOption(deliveryOption)
        val response = post<BackendQPayOrderDto, BackendQPayCheckoutRequestDto>(
            path = "/v1/orders/checkout/qpay",
            body = BackendQPayCheckoutRequestDto(
                items = items.map { item ->
                    BackendQPayCheckoutItemDto(
                        productId = item.productId,
                        size = item.size,
                        quantity = item.quantity,
                        color = item.color
                    )
                },
                deliveryOption = option,
                deliveryAddress = if (option == "delivery") {
                    makeAddress(deliveryAddress, structuredDelivery)
                } else {
                    null
                },
                notes = notes?.trim()?.takeIf { it.isNotEmpty() },
                couponIds = couponIds.takeIf { it.isNotEmpty() }
            ),
            idempotencyKey = idempotencyKey
        )
        val paymentSession = response.paymentSession
            ?: throw IllegalStateException("Төлбөрийн мэдээлэл дутуу байна")

        return QPayCheckoutSession(
            orderId = response.id,
            subtotal = response.subtotal,
            deliveryFee = response.deliveryFee,
            total = response.total,
            invoice = paymentSession.toInvoice()
        )
    }

    suspend fun getCheckoutStatus(orderId: String): QPayCheckoutStatus {
        val response = get<BackendQPayOrderDto>("/v1/orders/$orderId/payment-status")
        val paymentSession = response.paymentSession
        return QPayCheckoutStatus(
            orderId = response.id,
            status = response.status,
            paymentStatus = response.paymentStatus,
            isPaid = response.paymentStatus.equals("paid", ignoreCase = true),
            invoiceId = paymentSession?.invoiceId.orEmpty(),
            paidAmount = paymentSession?.paidAmount,
            sessionState = paymentSession?.status ?: response.paymentStatus
        )
    }

    suspend fun cancelCheckout(orderId: String) {
        val order = post<BackendQPayOrderDto>(
            path = "/v1/orders/$orderId/cancel",
            idempotencyKey = UUID.randomUUID().toString()
        )
        // A previously cancelled order can still have a late payment awaiting refund.
        if (order.paymentStatus.equals("paid", ignoreCase = true)) throw OrderAlreadyPaidException()
    }

    fun pollCheckoutStatus(orderId: String): Flow<QPayCheckoutStatus> = flow {
        val startTime = System.currentTimeMillis()
        var interval = Constants.QPAY_INITIAL_POLL_INTERVAL_MS

        while (System.currentTimeMillis() - startTime < Constants.QPAY_TIMEOUT_MS) {
            val result = getCheckoutStatus(orderId)
            emit(result)
            if (result.isTerminalStatus()) {
                return@flow
            }
            delay(interval)
            interval = (interval * Constants.QPAY_BACKOFF_MULTIPLIER)
                .toLong()
                .coerceAtMost(Constants.QPAY_MAX_POLL_INTERVAL_MS)
        }
    }

    private fun QPayCheckoutStatus.isTerminalStatus(): Boolean {
        if (isPaid) return true
        if (status.equals("cancelled", ignoreCase = true)) return true
        return paymentStatus.equals("failed", ignoreCase = true) ||
            paymentStatus.equals("expired", ignoreCase = true) ||
            paymentStatus.equals("refunded", ignoreCase = true)
    }

    private suspend inline fun <reified T> get(path: String): T =
        execute(path = path, method = "GET", bodyJson = null, idempotencyKey = null)

    private suspend inline fun <reified T, reified B : Any> post(
        path: String,
        body: B,
        idempotencyKey: String?
    ): T = execute(
        path = path,
        method = "POST",
        bodyJson = json.encodeToString(body),
        idempotencyKey = idempotencyKey
    )

    private suspend inline fun <reified T> post(path: String, idempotencyKey: String): T =
        execute(
            path = path,
            method = "POST",
            bodyJson = null,
            idempotencyKey = idempotencyKey
        )

    private suspend inline fun <reified T> execute(
        path: String,
        method: String,
        bodyJson: String?,
        idempotencyKey: String?
    ): T {
        check(baseUrl.isNotBlank()) { "Backend base URL is missing" }
        val initialResponse = executeRequest(path, method, bodyJson, idempotencyKey, forceRefreshToken = false)
        val response = if (!initialResponse.isSuccessful && initialResponse.code in setOf(401, 403)) {
            executeRequest(path, method, bodyJson, idempotencyKey, forceRefreshToken = true)
        } else {
            initialResponse
        }

        if (!response.isSuccessful) {
            throw mapError(response.code, response.rawBody)
        }
        if (response.rawBody.isBlank()) {
            throw IllegalStateException("Серверээс хоосон хариу ирлээ")
        }
        return try {
            json.decodeFromString<T>(response.rawBody)
        } catch (error: SerializationException) {
            throw IllegalStateException("Серверийн хариуг уншиж чадсангүй", error)
        }
    }

    private suspend fun executeRequest(
        path: String,
        method: String,
        bodyJson: String?,
        idempotencyKey: String?,
        forceRefreshToken: Boolean
    ): BackendResponse {
        val requestBuilder = Request.Builder()
            .url("$baseUrl$path")
            .header("Authorization", "Bearer ${currentAuthToken(forceRefreshToken)}")
            .header("Accept", "application/json")

        currentAppCheckToken(forceRefreshToken)?.let { requestBuilder.header("X-Firebase-AppCheck", it) }
        idempotencyKey?.takeIf { it.isNotBlank() }
            ?.let { requestBuilder.header("Idempotency-Key", it) }

        val requestBody = bodyJson?.toRequestBody("application/json; charset=utf-8".toMediaType())
        when (method) {
            "GET" -> requestBuilder.get()
            "POST" -> requestBuilder.post(requestBody ?: ByteArray(0).toRequestBody(null))
            else -> error("Unsupported method: $method")
        }

        return withContext(Dispatchers.IO) {
            try {
                httpClient.newCall(requestBuilder.build()).execute().use { response ->
                    BackendResponse(
                        code = response.code,
                        isSuccessful = response.isSuccessful,
                        rawBody = response.body?.string().orEmpty()
                    )
                }
            } catch (error: IOException) {
                throw IllegalStateException("Сервертэй холбогдож чадсангүй", error)
            }
        }
    }

    private suspend fun currentAuthToken(forceRefresh: Boolean): String {
        val currentUser = auth.currentUser ?: throw IllegalStateException("Нэвтэрч орно уу")
        return currentUser.getIdToken(forceRefresh).await().token
            ?.takeIf { it.isNotBlank() }
            ?: throw IllegalStateException("Нэвтэрч орно уу")
    }

    private suspend fun currentAppCheckToken(forceRefresh: Boolean): String? {
        if (QaEnvironment.enabled) return null
        return appCheckToken(forceRefresh)
            ?.takeIf { it.isNotBlank() }
            ?: throw IllegalStateException("Аппын баталгаажуулалт амжилтгүй боллоо")
    }

    private data class BackendResponse(
        val code: Int,
        val isSuccessful: Boolean,
        val rawBody: String
    )

    private fun normalizeDeliveryOption(rawValue: String): String =
        if (rawValue.equals("pickup", ignoreCase = true)) "pickup" else "delivery"

    private fun makeAddress(
        fallbackAddress: String,
        structuredDelivery: StructuredDeliveryAddress?
    ): BackendAddressDto {
        if (structuredDelivery != null) {
            return BackendAddressDto(
                id = addressId(structuredDelivery.deliveryAddress),
                city = "Улаанбаатар",
                district = structuredDelivery.district,
                districtId = structuredDelivery.districtId,
                khoroo = structuredDelivery.khoroo,
                horooId = structuredDelivery.horooId,
                building = structuredDelivery.building,
                apartment = structuredDelivery.apartment,
                formatted = structuredDelivery.deliveryAddress
            )
        }

        val parts = fallbackAddress.split(",").map { it.trim() }
        return BackendAddressDto(
            id = addressId(fallbackAddress),
            city = "Улаанбаатар",
            district = parts.getOrElse(1) { "" },
            districtId = null,
            khoroo = parts.getOrElse(2) { "" },
            horooId = null,
            building = parts.getOrElse(3) { fallbackAddress },
            apartment = parts.getOrElse(4) { "" },
            formatted = fallbackAddress
        )
    }

    private fun addressId(address: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(address.toByteArray(Charsets.UTF_8))
        val bytes = ByteBuffer.wrap(digest)
        return UUID(bytes.long, bytes.long).toString().uppercase(Locale.ROOT)
    }

    private fun mapError(statusCode: Int, rawBody: String): IllegalStateException {
        val backendError = runCatching {
            json.decodeFromString<BackendErrorDto>(rawBody)
        }.getOrNull()

        val message = when (backendError?.code) {
            "phone_required" -> "Утасны дугаараа баталгаажуулна уу"
            "delivery_address_required" -> "Хүргэлтийн хаягаа дахин шалгана уу"
            "qpay_config_missing",
            "qpay_auth_failed",
            "qpay_auth_invalid" -> "QPay одоогоор ашиглах боломжгүй байна. Түр хүлээгээд дахин оролдоно уу."
            "qpay_invoice_failed",
            "qpay_invoice_invalid" -> "QPay нэхэмжлэх үүсгэж чадсангүй. Дахин оролдоно уу."
            "qpay_check_failed" -> "Төлбөрийн төлөвийг шалгаж чадсангүй. Дахин оролдоно уу."
            else -> backendError?.error?.takeIf { it.isNotBlank() }
                ?: when (statusCode) {
                    401 -> "Нэвтрэлт шаардлагатай байна"
                    403 -> "Энэ үйлдлийг хийх эрхгүй байна"
                    404 -> "Мэдээлэл олдсонгүй"
                    in 400..499 -> "Илгээсэн мэдээллийг шалгана уу"
                    else -> "Сервер дээр алдаа гарлаа"
                }
        }
        val earlierOrderId = backendError?.details?.get("orderId")?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
        return when {
            statusCode == 409 && backendError?.code == "order_already_paid" -> OrderAlreadyPaidException()
            statusCode == 409 && backendError?.code == "checkout_recovery_required" -> CheckoutRecoveryRequiredException(message)
            backendError?.code == "earlier_order_paid" && earlierOrderId != null -> EarlierOrderPaidException(earlierOrderId)
            backendError?.code in setOf("earlier_order_unresolved", "checkout_in_progress") -> CheckoutBusyException()
            else -> CouponErrorCode.fromRaw(backendError?.code)?.let(::CouponException) ?: IllegalStateException(message)
        }
    }

    private fun BackendPaymentSessionDto.toInvoice(): QPayInvoice {
        return QPayInvoice(
            invoiceId = invoiceId.orEmpty(),
            qrText = qrText.orEmpty(),
            qrImage = qrImage?.takeIf { it.isNotBlank() },
            deepLinks = deepLinks.map { deepLink ->
                QPayDeepLink(
                    name = deepLink.name,
                    description = deepLink.description,
                    logo = deepLink.logo,
                    link = deepLink.link
                )
            }
        )
    }
}
