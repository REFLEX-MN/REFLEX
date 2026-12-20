package mn.reflex.core.data.backend

import mn.reflex.core.network.firebase.appCheckToken
import com.google.firebase.auth.FirebaseAuth
import java.io.IOException
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import mn.reflex.core.common.IoDispatcher
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request

@Singleton
class AccountApiClient @Inject constructor(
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

    suspend fun deleteAccount() = withContext(ioDispatcher) {
        val response = executeDelete(forceRefreshToken = false).let { initialResponse ->
            if (!initialResponse.isSuccessful && initialResponse.code in setOf(401, 403)) {
                executeDelete(forceRefreshToken = true)
            } else {
                initialResponse
            }
        }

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

    private suspend fun executeDelete(forceRefreshToken: Boolean): BackendResponse {
        val baseUrl = backendEnvironment.baseUrl.trim()
        if (baseUrl.isBlank()) {
            throw IllegalStateException("Серверийн хаяг олдсонгүй")
        }

        val token = auth.currentUser?.getIdToken(forceRefreshToken)?.await()?.token
            ?.takeIf { it.isNotBlank() }
            ?: throw IllegalStateException("Нэвтэрч орно уу")

        val requestBuilder = Request.Builder()
            .url("$baseUrl/v1/me".toHttpUrl())
            .header("Authorization", "Bearer $token")
            .header("Accept", "application/json")
            .delete()

        currentAppCheckToken()?.let { appCheckToken ->
            requestBuilder.header("X-Firebase-AppCheck", appCheckToken)
        }

        try {
            httpClient.newCall(requestBuilder.build()).execute().use { response ->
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
                403 -> "Энэ бүртгэлийг устгах боломжгүй байна"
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
    private data class SuccessDto(
        val ok: Boolean = true
    )

    @Serializable
    private data class BackendErrorResponse(
        val error: String? = null,
        val code: String? = null
    )
}
