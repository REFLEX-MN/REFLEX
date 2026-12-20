package mn.reflex.core.data.backend

import java.io.IOException
import java.time.Instant
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import mn.reflex.core.common.IoDispatcher
import mn.reflex.core.domain.model.Campaign
import mn.reflex.core.domain.model.CampaignLinkType
import mn.reflex.core.domain.model.Category
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.model.ProductImage
import mn.reflex.core.domain.model.ProductSize
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request

@Singleton
class CatalogProductsApiClient @Inject constructor(
    private val httpClient: OkHttpClient,
    private val backendEnvironment: BackendEnvironment,
    @IoDispatcher private val ioDispatcher: CoroutineDispatcher
) {
    private val json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
    }

    suspend fun fetchProducts(limit: Int = 500, categoryId: String? = null): List<Product> = withContext(ioDispatcher) {
        val url = catalogUrl("v1", "catalog", "products")
            .addQueryParameter("limit", limit.coerceIn(1, 500).toString())
            .apply {
                categoryId?.trim()?.takeIf { it.isNotBlank() }?.let { addQueryParameter("categoryId", it) }
            }
            .build()

        try {
            json.decodeFromString<List<CatalogProductDto>>(executeGet(url)).map { it.toProduct() }
        } catch (error: SerializationException) {
            throw IllegalStateException("Серверийн хариуг уншиж чадсангүй", error)
        }
    }

    suspend fun fetchProduct(id: String): Product = withContext(ioDispatcher) {
        val url = catalogUrl("v1", "catalog", "products", id).build()

        try {
            json.decodeFromString<CatalogProductDto>(executeGet(url)).toProduct()
        } catch (error: SerializationException) {
            throw IllegalStateException("Серверийн хариуг уншиж чадсангүй", error)
        }
    }

    /** Backend-ranked similar products for the PDP rail; same DTO shape as the list endpoint. */
    suspend fun fetchSimilarProducts(id: String): List<Product> = withContext(ioDispatcher) {
        val url = catalogUrl("v1", "catalog", "products", id, "similar").build()

        try {
            json.decodeFromString<List<CatalogProductDto>>(executeGet(url)).map { it.toProduct() }
        } catch (error: SerializationException) {
            throw IllegalStateException("Серверийн хариуг уншиж чадсангүй", error)
        }
    }

    suspend fun fetchCategories(): List<Category> = withContext(ioDispatcher) {
        val url = catalogUrl("v1", "catalog", "categories").build()

        try {
            json.decodeFromString<List<CatalogCategoryDto>>(executeGet(url)).map { it.toCategory() }
        } catch (error: SerializationException) {
            throw IllegalStateException("Серверийн хариуг уншиж чадсангүй", error)
        }
    }

    suspend fun fetchCampaigns(): List<Campaign> = withContext(ioDispatcher) {
        val url = catalogUrl("v1", "catalog", "campaigns").build()

        try {
            json.decodeFromString<List<CatalogCampaignDto>>(executeGet(url)).map { it.toCampaign() }
        } catch (error: SerializationException) {
            throw IllegalStateException("Серверийн хариуг уншиж чадсангүй", error)
        }
    }

    suspend fun searchProducts(query: String): List<Product> = withContext(ioDispatcher) {
        val trimmed = query.trim()
        if (trimmed.isBlank()) return@withContext emptyList()

        val url = catalogUrl("v1", "search")
            .addQueryParameter("q", trimmed)
            .build()

        try {
            json.decodeFromString<List<CatalogProductDto>>(executeGet(url)).map { it.toProduct() }
        } catch (error: SerializationException) {
            throw IllegalStateException("Серверийн хариуг уншиж чадсангүй", error)
        }
    }

    private fun catalogUrl(vararg pathSegments: String): HttpUrl.Builder {
        val baseUrl = backendEnvironment.baseUrl.trim()
        if (baseUrl.isBlank()) {
            throw IllegalStateException("Серверийн хаяг олдсонгүй")
        }

        return baseUrl.toHttpUrl().newBuilder().apply {
            pathSegments.forEach(::addPathSegment)
        }
    }

    private fun executeGet(url: HttpUrl): String {
        val requestBuilder = Request.Builder()
            .url(url)
            .header("Accept", "application/json")

        try {
            httpClient.newCall(requestBuilder.build()).execute().use { response ->
                val rawBody = response.body?.string().orEmpty()
                if (!response.isSuccessful) {
                    throw IllegalStateException("Catalog request failed: ${response.code}")
                }
                if (rawBody.isBlank()) {
                    throw IllegalStateException("Серверээс хоосон хариу ирлээ")
                }
                return rawBody
            }
        } catch (error: IOException) {
            throw IOException("Сервертэй холбогдож чадсангүй", error)
        }
    }
}

@Serializable
private data class CatalogProductDto(
    val id: String,
    val name: String,
    val description: String = "",
    val price: Long,
    val salePrice: Long? = null,
    val preorder: mn.reflex.core.domain.model.ProductPreorder? = null,
    val images: List<CatalogProductImageDto> = emptyList(),
    @SerialName("videoUrl") val videoUrl: String? = null,
    val colors: List<String>? = null,
    val sizes: List<String> = emptyList(),
    val stock: Map<String, Int>? = null,
    val categoryId: String? = null,
    val featured: Boolean = false,
    val isNewArrival: Boolean = false,
    val status: String = "active",
    @SerialName("externalUrl") val externalUrl: String? = null,
    val ratingAvg: Double? = null,
    val ratingCount: Int? = null,
    // Shop stats, flash-sale end and write time (backend #40). Older payloads omit them.
    val soldCount: Int? = null,
    val saleEndsAt: String? = null,
    val updatedAt: String? = null,
    val createdAt: String? = null
) {
    fun toProduct(): Product {
        return Product(
            id = id,
            name = name,
            description = description,
            price = price,
            salePrice = salePrice,
            preorder = preorder?.takeIf { it.etaMinDays >= 0 && it.etaMaxDays >= it.etaMinDays },
            images = images.sortedBy { it.sortOrder }.map { it.toProductImage() },
            // Blank video URLs from the backend collapse to null (no video page).
            videoUrl = videoUrl?.trim()?.takeIf { it.isNotEmpty() },
            colors = colors.orEmpty(),
            sizes = sizes.mapNotNull(ProductSize::fromRaw),
            stock = stock?.toProductStock(),
            isFeatured = featured,
            isNewArrival = isNewArrival,
            categoryId = categoryId,
            externalUrl = externalUrl,
            ratingAvg = ratingAvg,
            ratingCount = ratingCount ?: 0,
            soldCount = soldCount?.coerceAtLeast(0) ?: 0,
            saleEndsAtMillis = saleEndsAt.toEpochMillisOrNull(),
            updatedAtMillis = updatedAt.toEpochMillisOrNull(),
            createdAt = createdAt.toEpochMillis()
        )
    }
}

private fun Map<String, Int>.toProductStock(): Map<ProductSize, Int> = mapNotNull { (size, count) ->
    ProductSize.fromRaw(size)?.let { it to count.coerceAtLeast(0) }
}.toMap()

@Serializable
private data class CatalogProductImageDto(
    val url: String,
    val thumbnailUrl: String? = null,
    val color: String? = null,
    val isVideo: Boolean = false,
    val sortOrder: Int = 0
) {
    fun toProductImage(): ProductImage = ProductImage(
        url = url,
        thumbnailUrl = thumbnailUrl,
        color = color?.trim()?.takeIf { it.isNotBlank() },
        isVideo = isVideo,
        sortOrder = sortOrder
    )
}

@Serializable
private data class CatalogCategoryDto(
    val id: String,
    val name: String,
    val icon: String? = null,
    @SerialName("imageUrl") val imageUrl: String? = null,
    val sortOrder: Int = 0
) {
    fun toCategory(): Category = Category(
        id = id,
        name = name,
        icon = icon,
        imageUrl = imageUrl,
        sortOrder = sortOrder
    )
}

@Serializable
private data class CatalogCampaignDto(
    val id: String,
    val title: String,
    val subtitle: String? = null,
    @SerialName("imageUrl") val imageUrl: String? = null,
    @SerialName("videoUrl") val videoUrl: String? = null,
    val ctaText: String? = null,
    val linkType: String = "none",
    val linkId: String? = null,
    @SerialName("externalUrl") val externalUrl: String? = null,
    val isActive: Boolean = true,
    val sortOrder: Int = 0
) {
    fun toCampaign(): Campaign = Campaign(
        id = id,
        title = title,
        subtitle = subtitle,
        imageUrl = imageUrl?.trim().orEmpty(),
        videoUrl = videoUrl?.trim()?.takeIf { it.isNotEmpty() },
        ctaText = ctaText ?: "ҮЗЭХ",
        linkType = parseCampaignLinkType(linkType),
        linkId = linkId,
        externalUrl = externalUrl,
        isActive = isActive,
        sortOrder = sortOrder
    )

    private fun parseCampaignLinkType(raw: String): CampaignLinkType {
        return when (raw.trim().lowercase()) {
            "category" -> CampaignLinkType.CATEGORY
            "product" -> CampaignLinkType.PRODUCT
            "collection" -> CampaignLinkType.COLLECTION
            "external", "url" -> CampaignLinkType.EXTERNAL
            else -> CampaignLinkType.NONE
        }
    }
}


private fun String?.toEpochMillis(): Long {
    val raw = this ?: return 0L
    return runCatching { Instant.parse(raw).toEpochMilli() }.getOrDefault(0L)
}
