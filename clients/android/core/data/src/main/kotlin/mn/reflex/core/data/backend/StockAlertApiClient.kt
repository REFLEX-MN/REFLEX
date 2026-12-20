package mn.reflex.core.data.backend

import mn.reflex.core.network.firebase.appCheckToken
import com.google.firebase.auth.FirebaseAuth
import java.io.IOException
import java.time.Instant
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
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.model.StockAlert
import mn.reflex.core.domain.model.StockAlertStatus
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/**
 * Back-in-stock alert endpoints (/v1/stock-alerts, auth required).
 * One alert per user/product/size; productId is the backend string id.
 */
@Singleton
class StockAlertApiClient @Inject constructor(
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

    suspend fun createAlert(productId: String, size: String) {
        send(method = "POST", productId = productId, size = size)
    }

    suspend fun deleteAlert(productId: String, size: String) {
        send(method = "DELETE", productId = productId, size = size)
    }

    suspend fun fetchAlerts(): List<StockAlert> = withContext(ioDispatcher) {
        val response = executeWithAuthRetry(method = "GET", body = null)

        if (!response.isSuccessful) {
            throw mapError(response.code, response.rawBody)
        }

        try {
            json.decodeFromString<List<StockAlertDto>>(response.rawBody)
                .mapNotNull { it.toStockAlert() }
        } catch (error: SerializationException) {
            throw IllegalStateException("Серверийн хариуг уншиж чадсангүй", error)
        }
    }

    private suspend fun send(method: String, productId: String, size: String) = withContext(ioDispatcher) {
        val response = executeWithAuthRetry(
            method = method,
            body = StockAlertRequest(productId = productId, size = size)
        )

        if (!response.isSuccessful) {
            throw mapError(response.code, response.rawBody)
        }
    }

    private suspend fun executeWithAuthRetry(method: String, body: StockAlertRequest?): BackendResponse {
        val initialResponse = executeRequest(method, body, forceRefreshToken = false)
        return if (!initialResponse.isSuccessful && initialResponse.code in setOf(401, 403)) {
            executeRequest(method, body, forceRefreshToken = true)
        } else {
            initialResponse
        }
    }

    private suspend fun executeRequest(
        method: String,
        body: StockAlertRequest?,
        forceRefreshToken: Boolean
    ): BackendResponse {
        val baseUrl = backendEnvironment.baseUrl.trim()
        if (baseUrl.isBlank()) {
            throw IllegalStateException("Серверийн хаяг олдсонгүй")
        }

        val token = auth.currentUser?.getIdToken(forceRefreshToken)?.await()?.token
            ?.takeIf { it.isNotBlank() }
            ?: throw IllegalStateException("Нэвтэрч орно уу")

        val requestBody = body?.let {
            json.encodeToString(it).toRequestBody("application/json; charset=utf-8".toMediaType())
        }
        val request = Request.Builder()
            .url("$baseUrl/v1/stock-alerts".toHttpUrl())
            .header("Authorization", "Bearer $token")
            .header("Accept", "application/json")
            .method(method, requestBody)
            .apply {
                currentAppCheckToken()?.let { appCheckToken ->
                    header("X-Firebase-AppCheck", appCheckToken)
                }
            }
            .build()

        try {
            httpClient.newCall(request).execute().use { response ->
                return BackendResponse(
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
                in 400..499 -> "Илгээсэн мэдээллийг шалгана уу"
                else -> "Сервер дээр алдаа гарлаа"
            }

        return IllegalStateException(message)
    }

    private data class BackendResponse(
        val code: Int,
        val isSuccessful: Boolean,
        val rawBody: String
    )

    @Serializable
    private data class StockAlertRequest(
        val productId: String,
        val size: String
    )

    @Serializable
    private data class StockAlertDto(
        val productId: String,
        val size: String,
        // New v2 contract fields; both are decoded defensively so payloads from
        // the previous backend (no status/triggeredAt) still parse.
        val status: String? = null,
        val triggeredAt: String? = null
    ) {
        // Alerts for sizes this app version does not know are dropped.
        fun toStockAlert(): StockAlert? =
            ProductSize.fromRaw(size)?.let { size ->
                StockAlert(
                    productId = productId,
                    size = size,
                    // Missing/unknown status means an armed alert (backward compat).
                    status = if (status.equals("triggered", ignoreCase = true)) {
                        StockAlertStatus.TRIGGERED
                    } else {
                        StockAlertStatus.ACTIVE
                    },
                    triggeredAtMillis = triggeredAt?.let { raw ->
                        runCatching { Instant.parse(raw).toEpochMilli() }.getOrNull()
                    }
                )
            }
    }

    @Serializable
    private data class BackendErrorResponse(
        val error: String? = null
    )
}
