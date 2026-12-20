package mn.reflex.core.data.backend

import mn.reflex.core.network.firebase.appCheckToken
import com.google.firebase.auth.FirebaseAuth
import java.io.IOException
import java.time.Instant
import java.util.Locale
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import mn.reflex.core.common.IoDispatcher
import mn.reflex.core.domain.model.ProductReview
import mn.reflex.core.domain.model.ReviewStatus
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

@Singleton
class ReviewApiClient @Inject constructor(
    private val auth: FirebaseAuth,
    private val httpClient: OkHttpClient,
    private val backendEnvironment: BackendEnvironment,
    @IoDispatcher private val ioDispatcher: CoroutineDispatcher
) {
    private val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
        explicitNulls = false
    }

    suspend fun submitProductReview(
        productId: String,
        userName: String,
        rating: Int,
        title: String?,
        comment: String?
    ): ProductReview = withContext(ioDispatcher) {
        val body = ReviewSubmissionRequest(
            productId = productId,
            userName = userName,
            rating = rating.coerceIn(1, 5),
            title = title?.trim()?.takeIf { it.isNotEmpty() },
            comment = comment?.trim()?.takeIf { it.isNotEmpty() }
        )

        val response = executePost(body, forceRefreshToken = false).let { initialResponse ->
            if (!initialResponse.isSuccessful && initialResponse.code in setOf(401, 403)) {
                executePost(body, forceRefreshToken = true)
            } else {
                initialResponse
            }
        }

        if (!response.isSuccessful) {
            throw mapError(response.code, response.rawBody)
        }

        try {
            json.decodeFromString<ReviewResponseDto>(response.rawBody).toProductReview()
        } catch (error: SerializationException) {
            throw IllegalStateException("Серверийн хариуг уншиж чадсангүй", error)
        }
    }

    private suspend fun executePost(
        body: ReviewSubmissionRequest,
        forceRefreshToken: Boolean
    ): BackendPostResponse {
        val baseUrl = backendEnvironment.baseUrl.trim()
        if (baseUrl.isBlank()) {
            throw IllegalStateException("Серверийн хаяг олдсонгүй")
        }

        val token = auth.currentUser?.getIdToken(forceRefreshToken)?.await()?.token
            ?.takeIf { it.isNotBlank() }
            ?: throw IllegalStateException("Нэвтэрч орно уу")

        val requestBuilder = Request.Builder()
            .url("$baseUrl/v1/reviews".toHttpUrl())
            .header("Authorization", "Bearer $token")
            .header("Accept", "application/json")
            .post(json.encodeToString(body).toRequestBody("application/json; charset=utf-8".toMediaType()))

        currentAppCheckToken()?.let { appCheckToken ->
            requestBuilder.header("X-Firebase-AppCheck", appCheckToken)
        }

        try {
            httpClient.newCall(requestBuilder.build()).execute().use { response ->
                return BackendPostResponse(
                    code = response.code,
                    isSuccessful = response.isSuccessful,
                    rawBody = response.body?.string().orEmpty()
                )
            }
        } catch (error: IOException) {
            throw IOException("Сервертэй холбогдож чадсангүй", error)
        }
    }

    private suspend fun currentAppCheckToken(): String? =
        runCatching {
            appCheckToken()
        }.getOrNull()?.takeIf { it.isNotBlank() }

    private fun mapError(statusCode: Int, rawBody: String): RuntimeException {
        val backendError = runCatching {
            json.decodeFromString<BackendErrorResponse>(rawBody)
        }.getOrNull()

        val message = backendError?.error?.takeIf { it.isNotBlank() }
            ?: when (statusCode) {
                401 -> "Нэвтэрч орно уу"
                403 -> "Энэ үйлдлийг хийх боломжгүй байна"
                409 -> "Та энэ бүтээгдэхүүнд сэтгэгдэл үлдээсэн байна"
                in 400..499 -> "Илгээсэн мэдээллийг шалгана уу"
                else -> "Сервер дээр алдаа гарлаа"
            }

        return IllegalStateException(message)
    }

    private data class BackendPostResponse(
        val code: Int,
        val isSuccessful: Boolean,
        val rawBody: String
    )

    @Serializable
    private data class ReviewSubmissionRequest(
        val productId: String,
        val userName: String,
        val rating: Int,
        val title: String? = null,
        val comment: String? = null
    )

    @Serializable
    private data class ReviewResponseDto(
        val id: String,
        val productId: String,
        val userId: String,
        val userName: String,
        val rating: Int,
        val title: String? = null,
        val comment: String? = null,
        val status: String = "pending",
        val isVerifiedPurchase: Boolean = false,
        val createdAt: String? = null
    ) {
        fun toProductReview(): ProductReview = ProductReview(
            id = id,
            productId = productId,
            userId = userId,
            userName = userName,
            rating = rating.coerceIn(1, 5),
            title = title,
            comment = comment,
            createdAt = createdAt.toEpochMillis(),
            isVerifiedPurchase = isVerifiedPurchase,
            status = status.toReviewStatus()
        )
    }

    @Serializable
    private data class BackendErrorResponse(
        val error: String? = null,
        val code: String? = null
    )
}

private fun String?.toEpochMillis(): Long {
    val raw = this ?: return System.currentTimeMillis()
    return runCatching { Instant.parse(raw).toEpochMilli() }.getOrDefault(System.currentTimeMillis())
}

private fun String.toReviewStatus(): ReviewStatus =
    when (lowercase(Locale.ROOT)) {
        "approved" -> ReviewStatus.APPROVED
        "rejected" -> ReviewStatus.REJECTED
        else -> ReviewStatus.PENDING
    }
