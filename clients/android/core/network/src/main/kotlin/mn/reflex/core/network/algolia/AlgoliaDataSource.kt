package mn.reflex.core.network.algolia

import java.io.IOException
import java.util.Locale
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import mn.reflex.core.common.IoDispatcher
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.model.ProductImage
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.network.BuildConfig
import mn.reflex.core.network.QaEnvironment
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

@Singleton
class AlgoliaDataSource @Inject constructor(
    private val httpClient: OkHttpClient,
    @IoDispatcher private val ioDispatcher: CoroutineDispatcher
) {
    private val json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
    }

    private var cachedConfig: AlgoliaSearchConfig? = null
    private var cachedConfigAtMs: Long = 0

    suspend fun search(query: String): List<Product> = withContext(ioDispatcher) {
        check(!QaEnvironment.enabled) { "Hosted search is disabled in emulator QA" }
        val trimmed = query.trim()
        if (trimmed.isBlank()) return@withContext emptyList()

        val config = searchConfig()
        check(config.isUsable) { "Search is not configured" }

        val requestPayload = AlgoliaSearchRequest(
            query = trimmed,
            attributesToRetrieve = listOf(
                "objectID",
                "name",
                "description",
                "price",
                "salePrice",
                "saleEndsAt",
                "images",
                "sizes",
                "stock",
                "colors",
                "categoryId",
                "featured",
                "isNew",
                "isNewArrival",
                "active",
                "status",
                "externalUrl",
                "videoUrl"
            )
        )
        val requestBody = json.encodeToString(requestPayload)
            .toRequestBody("application/json".toMediaType())
        val algoliaHost = "${config.appId.lowercase(Locale.ROOT)}-dsn.algolia.net"
        val url = "https://$algoliaHost".toHttpUrl().newBuilder()
            .addPathSegment("1")
            .addPathSegment("indexes")
            .addPathSegment(config.indexName)
            .addPathSegment("query")
            .build()
        val request = Request.Builder()
            .url(url)
            .post(requestBody)
            .header("Accept", "application/json")
            .header("Content-Type", "application/json")
            .header("X-Algolia-Application-Id", config.appId)
            .header("X-Algolia-API-Key", config.searchApiKey)
            .build()

        try {
            httpClient.newCall(request).execute().use { response ->
                val rawBody = response.body?.string().orEmpty()
                if (!response.isSuccessful) {
                    cachedConfig = null
                    throw IllegalStateException("Algolia search failed: ${response.code}")
                }
                if (rawBody.isBlank()) {
                    throw IllegalStateException("Algolia search returned an empty body")
                }
                json.decodeFromString<AlgoliaSearchResponse>(rawBody)
                    .hits
                    .mapNotNull { it.toProduct() }
            }
        } catch (error: SerializationException) {
            throw IllegalStateException("Algolia search response could not be read", error)
        } catch (error: IOException) {
            throw IOException("Algolia search could not connect", error)
        }
    }

    private fun searchConfig(): AlgoliaSearchConfig {
        cachedConfig
            ?.takeIf { it.isUsable && System.currentTimeMillis() - cachedConfigAtMs < CONFIG_CACHE_TTL_MS }
            ?.let { return it }

        val baseUrl = BuildConfig.REFLEX_BACKEND_BASE_URL.trim().removeSuffix("/")
        if (baseUrl.isBlank()) return AlgoliaSearchConfig.Empty

        val url = baseUrl.toHttpUrl().newBuilder()
            .addPathSegment("v1")
            .addPathSegment("search")
            .addPathSegment("config")
            .build()
        val request = Request.Builder()
            .url(url)
            .header("Accept", "application/json")
            .build()

        httpClient.newCall(request).execute().use { response ->
            val rawBody = response.body?.string().orEmpty()
            if (!response.isSuccessful) {
                throw IllegalStateException("Search config request failed: ${response.code}")
            }
            if (rawBody.isBlank()) {
                throw IllegalStateException("Search config returned an empty body")
            }
            return json.decodeFromString<AlgoliaSearchConfig>(rawBody).also {
                cachedConfig = it
                cachedConfigAtMs = System.currentTimeMillis()
            }
        }
    }

    private companion object {
        const val CONFIG_CACHE_TTL_MS = 15 * 60 * 1000L
    }
}

@Serializable
private data class AlgoliaSearchConfig(
    val appId: String = "",
    val searchApiKey: String = "",
    val indexName: String = "products"
) {
    val isUsable: Boolean
        get() = appId.isNotBlank() && searchApiKey.isNotBlank() && indexName.isNotBlank()

    companion object {
        val Empty = AlgoliaSearchConfig()
    }
}

@Serializable
private data class AlgoliaSearchRequest(
    val query: String,
    val hitsPerPage: Int = 50,
    val attributesToRetrieve: List<String>
)

@Serializable
private data class AlgoliaSearchResponse(
    val hits: List<AlgoliaHit> = emptyList()
)

@Serializable
private data class AlgoliaHit(
    @SerialName("objectID") val objectId: String,
    val name: String,
    val description: String = "",
    val price: Double,
    val salePrice: Double? = null,
    // ISO sale end; a past value means no sale (records lag a few minutes).
    val saleEndsAt: String? = null,
    val images: List<JsonElement> = emptyList(),
    val sizes: List<String> = emptyList(),
    val stock: Map<String, Int> = emptyMap(),
    val colors: List<String> = emptyList(),
    val categoryId: String? = null,
    val featured: Boolean = false,
    val isNew: Boolean? = null,
    val isNewArrival: Boolean? = null,
    val active: Boolean? = null,
    val status: String? = null,
    val externalUrl: String? = null,
    val videoUrl: String? = null
) {
    fun toProduct(): Product? {
        if (!isActive()) return null
        val resolvedPrice = price.toLong()
        val resolvedSalePrice = salePrice?.toLong()

        return Product(
            id = objectId,
            name = name,
            description = description,
            price = resolvedPrice,
            salePrice = resolvedSalePrice,
            images = images.mapIndexedNotNull { index, element -> element.toProductImage(index) },
            videoUrl = videoUrl,
            colors = colors,
            sizes = sizes.mapNotNull(ProductSize::fromRaw),
            stock = stock.mapNotNull { (size, count) ->
                ProductSize.fromRaw(size)?.let { it to count.coerceAtLeast(0) }
            }.toMap(),
            isFeatured = featured,
            isNewArrival = isNewArrival ?: isNew ?: false,
            categoryId = categoryId,
            externalUrl = externalUrl,
            saleEndsAtMillis = saleEndsAt?.let { raw -> runCatching { java.time.Instant.parse(raw).toEpochMilli() }.getOrNull() }
        )
    }

    private fun isActive(): Boolean {
        if (active == false) return false
        return status?.trim()?.lowercase(Locale.ROOT)?.let { it == "active" } ?: true
    }
}

private fun JsonElement.toProductImage(index: Int): ProductImage? {
    val url = when (this) {
        is JsonPrimitive -> contentOrNull
        is JsonObject -> stringValue("url", "imageUrl", "imageURL")
        else -> null
    }?.trim()?.takeIf { it.isNotBlank() } ?: return null

    return ProductImage(
        url = url,
        thumbnailUrl = (this as? JsonObject)?.stringValue("thumbnailUrl", "thumbnailURL"),
        color = (this as? JsonObject)?.stringValue("color"),
        isVideo = (this as? JsonObject)?.booleanValue("isVideo") ?: false,
        sortOrder = (this as? JsonObject)?.intValue("sortOrder") ?: index
    )
}

private fun JsonObject.stringValue(vararg keys: String): String? =
    keys.firstNotNullOfOrNull { key ->
        this[key]?.jsonPrimitive?.contentOrNull?.trim()?.takeIf { it.isNotBlank() }
    }

private fun JsonObject.booleanValue(key: String): Boolean? =
    this[key]?.jsonPrimitive?.contentOrNull?.toBooleanStrictOrNull()

private fun JsonObject.intValue(key: String): Int? =
    this[key]?.jsonPrimitive?.contentOrNull?.toIntOrNull()
