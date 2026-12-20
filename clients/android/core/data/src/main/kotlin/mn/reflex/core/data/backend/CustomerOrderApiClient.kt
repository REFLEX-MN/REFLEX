package mn.reflex.core.data.backend

import com.google.firebase.auth.FirebaseAuth
import mn.reflex.core.network.firebase.appCheckToken
import java.io.IOException
import java.time.Instant
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerializationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import mn.reflex.core.common.IoDispatcher
import mn.reflex.core.domain.model.OrderTimeline
import mn.reflex.core.domain.model.OrderTimelineStep
import mn.reflex.core.domain.model.OrderTimelineStepType
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

@Singleton
class CustomerOrderApiClient @Inject constructor(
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

    suspend fun hideOrderFromHistory(orderId: String) {
        post("/v1/orders/$orderId/archive")
    }

    suspend fun restoreOrderToHistory(orderId: String) {
        post("/v1/orders/$orderId/unarchive")
    }

    /** Server-derived status timeline for the order detail screen (owner or admin only). */
    suspend fun fetchOrderTimeline(orderId: String): OrderTimeline = withContext(ioDispatcher) {
        val response = executeWithAuthRetry("/v1/orders/$orderId/timeline", useGet = true)

        if (!response.isSuccessful) {
            throw mapError(response.code, response.rawBody)
        }

        try {
            json.decodeFromString<OrderTimelineDto>(response.rawBody).toOrderTimeline()
        } catch (error: SerializationException) {
            throw IllegalStateException("Серверийн хариуг уншиж чадсангүй", error)
        }
    }

    private suspend fun post(path: String) = withContext(ioDispatcher) {
        val response = executeWithAuthRetry(path, useGet = false)

        if (!response.isSuccessful) {
            throw mapError(response.code, response.rawBody)
        }

        if (response.rawBody.isNotBlank()) {
            try {
                json.decodeFromString<SuccessDto>(response.rawBody)
            } catch (error: SerializationException) {
                throw IllegalStateException("Серверийн хариуг уншиж чадсангүй", error)
            }
        }
    }

    private suspend fun executeWithAuthRetry(path: String, useGet: Boolean): BackendPostResponse {
        val initialResponse = executeRequest(path, useGet = useGet, forceRefreshToken = false)
        return if (!initialResponse.isSuccessful && initialResponse.code in setOf(401, 403)) {
            executeRequest(path, useGet = useGet, forceRefreshToken = true)
        } else {
            initialResponse
        }
    }

    private fun mapError(statusCode: Int, rawBody: String): RuntimeException {
        val backendError = runCatching {
            json.decodeFromString<BackendErrorResponse>(rawBody)
        }.getOrNull()

        val message = backendError?.error?.takeIf { it.isNotBlank() }
            ?: when (statusCode) {
                401 -> "Нэвтэрч орно уу"
                403 -> "Энэ захиалгыг өөрчлөх боломжгүй байна"
                404 -> "Захиалга олдсонгүй"
                in 400..499 -> "Илгээсэн мэдээллийг шалгана уу"
                else -> "Сервер дээр алдаа гарлаа"
            }

        return IllegalStateException(message)
    }

    private suspend fun executeRequest(
        path: String,
        useGet: Boolean,
        forceRefreshToken: Boolean
    ): BackendPostResponse {
        val baseUrl = backendEnvironment.baseUrl.trim()
        if (baseUrl.isBlank()) {
            throw IllegalStateException("Серверийн хаяг олдсонгүй")
        }

        val token = auth.currentUser?.getIdToken(forceRefreshToken)?.await()?.token
            ?.takeIf { it.isNotBlank() }
            ?: throw IllegalStateException("Нэвтэрч орно уу")

        val request = Request.Builder()
            .url("$baseUrl$path".toHttpUrl())
            .header("Authorization", "Bearer $token")
            .header("Accept", "application/json")
            .apply {
                if (useGet) get() else post(ByteArray(0).toRequestBody(null))
            }
            .apply {
                currentAppCheckToken()?.let { appCheckToken ->
                    header("X-Firebase-AppCheck", appCheckToken)
                }
            }
            .build()

        try {
            httpClient.newCall(request).execute().use { response ->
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

    private data class BackendPostResponse(
        val code: Int,
        val isSuccessful: Boolean,
        val rawBody: String
    )

    @Serializable
    private data class SuccessDto(
        val success: Boolean = true
    )

    @Serializable
    private data class BackendErrorResponse(
        val error: String? = null
    )

    @Serializable
    private data class OrderTimelineDto(
        val orderId: String,
        val status: String,
        val steps: List<OrderTimelineStepDto> = emptyList()
    ) {
        // Unknown step types from newer backends are dropped instead of failing the whole timeline.
        fun toOrderTimeline(): OrderTimeline = OrderTimeline(
            orderId = orderId,
            status = status,
            steps = steps.mapNotNull { it.toStep() }
        )
    }

    @Serializable
    private data class OrderTimelineStepDto(
        val type: String,
        val at: String? = null,
        val done: Boolean = false
    ) {
        fun toStep(): OrderTimelineStep? = OrderTimelineStepType.fromRaw(type)?.let { stepType ->
            OrderTimelineStep(
                type = stepType,
                atMillis = at?.let { raw -> runCatching { Instant.parse(raw).toEpochMilli() }.getOrNull() },
                done = done
            )
        }
    }
}
