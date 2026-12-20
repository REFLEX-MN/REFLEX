package mn.reflex.core.network.firebase

import com.google.firebase.firestore.FirebaseFirestore
import java.io.IOException
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import mn.reflex.core.common.IoDispatcher
import mn.reflex.core.domain.model.BoxfoxDistrict
import mn.reflex.core.domain.model.BoxfoxGeoMetadata
import mn.reflex.core.domain.model.BoxfoxHoroo
import mn.reflex.core.network.BuildConfig
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request

@Singleton
class FirestoreDeliveryMetadataDataSource @Inject constructor(
    private val firestore: FirebaseFirestore,
    private val httpClient: OkHttpClient,
    @IoDispatcher private val ioDispatcher: CoroutineDispatcher
) {
    private val json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
    }

    suspend fun getBoxfoxGeoMetadata(): BoxfoxGeoMetadata = withContext(ioDispatcher) {
        runCatching { fetchBackendMetadata() }
            .getOrElse { fetchFirestoreMetadata() }
    }

    private suspend fun fetchBackendMetadata(): BoxfoxGeoMetadata {
        val baseUrl = BuildConfig.REFLEX_BACKEND_BASE_URL.trim().removeSuffix("/")
        if (baseUrl.isBlank()) {
            throw IllegalStateException("Backend base URL is missing")
        }

        val requestBuilder = Request.Builder()
            .url("$baseUrl/v1/delivery/metadata/boxfox".toHttpUrl())
            .header("Accept", "application/json")

        currentAppCheckToken()?.let { token ->
            requestBuilder.header("X-Firebase-AppCheck", token)
        }

        try {
            httpClient.newCall(requestBuilder.build()).execute().use { response ->
                val rawBody = response.body?.string().orEmpty()
                if (!response.isSuccessful) {
                    throw IllegalStateException("Delivery metadata request failed: ${response.code}")
                }
                if (rawBody.isBlank()) {
                    throw IllegalStateException("Delivery metadata returned an empty body")
                }
                return json.decodeFromString<BackendBoxfoxGeoMetadataDto>(rawBody).toDomain()
            }
        } catch (error: SerializationException) {
            throw IllegalStateException("Delivery metadata response could not be read", error)
        } catch (error: IOException) {
            throw IOException("Delivery metadata could not connect", error)
        }
    }

    private suspend fun fetchFirestoreMetadata(): BoxfoxGeoMetadata {
        val snapshot = firestore.collection("deliveryMetadata")
            .document("boxfox")
            .get()
            .await()

        val data = snapshot.data ?: return BoxfoxGeoMetadata()
        return BoxfoxGeoMetadata(
            districts = SchemaCompat.mapList(data, "duuregList").mapNotNull { entry ->
                val id = SchemaCompat.long(entry, "id")?.toInt() ?: return@mapNotNull null
                BoxfoxDistrict(
                    id = id,
                    code = SchemaCompat.string(entry, "code") ?: "",
                    name = SchemaCompat.string(entry, "name") ?: return@mapNotNull null
                )
            },
            horoos = SchemaCompat.mapList(data, "horooList").mapNotNull { entry ->
                val id = SchemaCompat.long(entry, "id")?.toInt() ?: return@mapNotNull null
                val duuregId = SchemaCompat.long(entry, "duuregId")?.toInt() ?: return@mapNotNull null
                BoxfoxHoroo(
                    id = id,
                    code = SchemaCompat.string(entry, "code") ?: "",
                    name = SchemaCompat.string(entry, "name") ?: return@mapNotNull null,
                    duuregId = duuregId
                )
            }
        )
    }

    private suspend fun currentAppCheckToken(): String? =
        runCatching {
            appCheckToken()
        }.getOrNull()?.takeIf { it.isNotBlank() }
}

@Serializable
private data class BackendBoxfoxGeoMetadataDto(
    val duuregList: List<BackendBoxfoxDistrictDto> = emptyList(),
    val horooList: List<BackendBoxfoxHorooDto> = emptyList()
) {
    fun toDomain(): BoxfoxGeoMetadata = BoxfoxGeoMetadata(
        districts = duuregList.map { it.toDomain() },
        horoos = horooList.map { it.toDomain() }
    )
}

@Serializable
private data class BackendBoxfoxDistrictDto(
    val id: Int,
    val code: String = "",
    val name: String
) {
    fun toDomain(): BoxfoxDistrict = BoxfoxDistrict(
        id = id,
        code = code,
        name = name
    )
}

@Serializable
private data class BackendBoxfoxHorooDto(
    val id: Int,
    val code: String = "",
    val name: String,
    @SerialName("duuregId") val districtId: Int
) {
    fun toDomain(): BoxfoxHoroo = BoxfoxHoroo(
        id = id,
        code = code,
        name = name,
        duuregId = districtId
    )
}
