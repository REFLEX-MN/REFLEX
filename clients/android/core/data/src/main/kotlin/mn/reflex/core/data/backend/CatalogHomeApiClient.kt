package mn.reflex.core.data.backend

import java.io.IOException
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.longOrNull
import mn.reflex.core.common.IoDispatcher
import mn.reflex.core.domain.model.Campaign
import mn.reflex.core.domain.model.CampaignLinkType
import mn.reflex.core.domain.model.Category
import mn.reflex.core.domain.model.FeaturedLinkMode
import mn.reflex.core.domain.model.HomeCampaign
import mn.reflex.core.domain.model.HomeCatalog
import mn.reflex.core.domain.model.HomeTakeover
import mn.reflex.core.domain.model.HomeCatalogSection
import mn.reflex.core.domain.model.HomeSectionKind
import mn.reflex.core.domain.model.HomeSectionLayoutSetting
import mn.reflex.core.domain.model.HomeSectionLinkMode
import mn.reflex.core.domain.model.HomeSectionSettings
import mn.reflex.core.domain.model.HomeSettings
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.model.ProductImage
import mn.reflex.core.domain.model.ProductSize
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request

@Singleton
class CatalogHomeApiClient @Inject constructor(
    private val httpClient: OkHttpClient,
    private val backendEnvironment: BackendEnvironment,
    @IoDispatcher private val ioDispatcher: CoroutineDispatcher
) {
    private val json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
    }

    suspend fun fetchHomeCatalog(): HomeCatalog = withContext(ioDispatcher) {
        val baseUrl = backendEnvironment.baseUrl.trim()
        if (baseUrl.isBlank()) {
            throw IllegalStateException("Серверийн хаяг олдсонгүй")
        }

        val requestBuilder = Request.Builder()
            .url("$baseUrl/v1/catalog/home".toHttpUrl())
            .header("Accept", "application/json")

        try {
            httpClient.newCall(requestBuilder.build()).execute().use { response ->
                val rawBody = response.body?.string().orEmpty()
                if (!response.isSuccessful) {
                    throw IllegalStateException("Home catalog request failed: ${response.code}")
                }
                if (rawBody.isBlank()) {
                    throw IllegalStateException("Серверээс хоосон хариу ирлээ")
                }
                try {
                    json.decodeFromString<HomeCatalogDto>(rawBody).toHomeCatalog()
                } catch (error: SerializationException) {
                    throw IllegalStateException("Серверийн хариуг уншиж чадсангүй", error)
                }
            }
        } catch (error: IOException) {
            throw IOException("Сервертэй холбогдож чадсангүй", error)
        }
    }
}

@Serializable
private data class HomeCatalogDto(
    val campaigns: List<CampaignDto> = emptyList(),
    val featuredProducts: List<ProductDto> = emptyList(),
    val newArrivals: List<ProductDto> = emptyList(),
    val saleProducts: List<ProductDto> = emptyList(),
    val homeSections: List<HomeSectionDto> = emptyList(),
    val categories: List<CategoryDto> = emptyList(),
    val homeSettings: HomeSettingsDto = HomeSettingsDto(),
    // v2.1 optional home fields; both may be missing or null.
    val campaign: HomeCampaignDto? = null,
    val takeover: HomeTakeoverDto? = null,
    val live: HomeLiveDto? = null
) {
    fun toHomeCatalog(): HomeCatalog = HomeCatalog(
        campaigns = campaigns.map { it.toCampaign() },
        featuredProducts = featuredProducts.map { it.toProduct() },
        newArrivals = newArrivals.map { it.toProduct() },
        saleProducts = saleProducts.map { it.toProduct() },
        homeSections = homeSections.map { it.toHomeCatalogSection() },
        categories = categories.map { it.toCategory() },
        homeSettings = homeSettings.toHomeSettings(),
        campaign = campaign?.toHomeCampaign(),
        takeover = takeover?.toHomeTakeover(),
        live = live?.toHomeLive()
    )
}

/**
 * "campaign" home field: { title, kicker?, imageUrl, videoUrl?, deepLink? }.
 * Missing/blank title or image yields null so the home cover block hides.
 * videoUrl is optional (legacy backends omit it); blank collapses to null.
 */
@Serializable
internal data class HomeCampaignDto(
    val title: String? = null,
    val kicker: String? = null,
    @SerialName("imageUrl") val imageUrl: String? = null,
    @SerialName("videoUrl") val videoUrl: String? = null,
    val deepLink: String? = null
) {
    fun toHomeCampaign(): HomeCampaign? {
        val validTitle = title?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        val validImage = imageUrl?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        return HomeCampaign(
            title = validTitle,
            kicker = kicker?.trim()?.takeIf { it.isNotEmpty() },
            imageUrl = validImage,
            videoUrl = videoUrl?.trim()?.takeIf { it.isNotEmpty() },
            deepLink = deepLink?.trim()?.takeIf { it.isNotEmpty() }
        )
    }
}

/**
 * "takeover" home field: { active, title, subtitle?, imageUrl, videoUrl?, deepLink?, endsAt? }.
 * The backend sends null unless active, but we also require active == true and
 * a usable title/image before rendering the full-screen cover.
 * endsAt is accepted as epoch millis or an ISO-8601 instant.
 * videoUrl is optional (legacy backends omit it); blank collapses to null.
 */
@Serializable
internal data class HomeTakeoverDto(
    val active: Boolean? = null,
    val title: String? = null,
    val subtitle: String? = null,
    @SerialName("imageUrl") val imageUrl: String? = null,
    @SerialName("videoUrl") val videoUrl: String? = null,
    val deepLink: String? = null,
    val endsAt: JsonPrimitive? = null
) {
    fun toHomeTakeover(): HomeTakeover? {
        if (active != true) return null
        val validTitle = title?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        val validImage = imageUrl?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        return HomeTakeover(
            title = validTitle,
            subtitle = subtitle?.trim()?.takeIf { it.isNotEmpty() },
            imageUrl = validImage,
            videoUrl = videoUrl?.trim()?.takeIf { it.isNotEmpty() },
            deepLink = deepLink?.trim()?.takeIf { it.isNotEmpty() },
            endsAtMillis = endsAt?.toEpochMillisOrNull()
        )
    }
}

private fun JsonPrimitive.toEpochMillisOrNull(): Long? {
    longOrNull?.let { return it }
    val raw = contentOrNull?.trim()?.takeIf { it.isNotEmpty() } ?: return null
    return runCatching { java.time.Instant.parse(raw).toEpochMilli() }.getOrNull()
}

@Serializable
private data class ProductDto(
    val id: String,
    val name: String,
    val description: String = "",
    val price: Long,
    val salePrice: Long? = null,
    val preorder: mn.reflex.core.domain.model.ProductPreorder? = null,
    val images: List<ProductImageDto> = emptyList(),
    @SerialName("videoUrl") val videoUrl: String? = null,
    val colors: List<String>? = null,
    val sizes: List<String> = emptyList(),
    val stock: Map<String, Int>? = null,
    val categoryId: String? = null,
    val featured: Boolean = false,
    val isNewArrival: Boolean = false,
    val status: String = "active",
    @SerialName("externalUrl") val externalUrl: String? = null,
    // Review aggregate, shop stats, flash-sale end and write time. Older payloads omit them.
    val ratingAvg: Double? = null,
    val ratingCount: Int? = null,
    val soldCount: Int? = null,
    val saleEndsAt: String? = null,
    val updatedAt: String? = null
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
            updatedAtMillis = updatedAt.toEpochMillisOrNull()
        )
    }
}

private fun Map<String, Int>.toProductStock(): Map<ProductSize, Int> = mapNotNull { (size, count) ->
    ProductSize.fromRaw(size)?.let { it to count.coerceAtLeast(0) }
}.toMap()

@Serializable
private data class ProductImageDto(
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
private data class CategoryDto(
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
private data class CampaignDto(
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


@Serializable
private data class HomeSectionDto(
    val id: String,
    val title: String,
    val kind: String = "manual",
    val productIds: List<String> = emptyList(),
    val categoryId: String? = null,
    val linkMode: String = "all",
    val linkCategoryId: String? = null,
    val layout: String = "horizontal",
    val isVisible: Boolean = true,
    val sortOrder: Int = 0,
    val products: List<ProductDto> = emptyList()
) {
    fun toHomeCatalogSection(): HomeCatalogSection = HomeCatalogSection(
        id = id,
        title = title,
        kind = parseHomeSectionKind(kind),
        productIds = productIds,
        categoryId = categoryId,
        linkMode = parseHomeSectionLinkMode(linkMode),
        linkCategoryId = linkCategoryId,
        layout = parseHomeSectionLayout(layout),
        isVisible = isVisible,
        sortOrder = sortOrder,
        products = products.map { it.toProduct() }
    )
}

@Serializable
private data class HomeSettingsDto(
    val featuredHeader: String = "Трэнд",
    val featuredProductIds: List<String> = emptyList(),
    val featuredLinkMode: String = "same_as_hero",
    val featuredHeroCampaignId: String? = null,
    val featuredCustomCategoryId: String? = null,
    val showFeaturedSection: Boolean = true,
    val showNewArrivalsSection: Boolean = true,
    val showSaleSection: Boolean = true,
    val showRecentlyViewedSection: Boolean = true,
    val homeSections: List<HomeSectionDto> = emptyList()
) {
    fun toHomeSettings(): HomeSettings = HomeSettings(
        featuredHeader = featuredHeader,
        featuredProductIds = featuredProductIds,
        featuredLinkMode = when (featuredLinkMode.lowercase()) {
            "custom", "custom_category", "custom_products" -> FeaturedLinkMode.CUSTOM
            else -> FeaturedLinkMode.SAME_AS_HERO
        },
        featuredHeroCampaignId = featuredHeroCampaignId,
        featuredCustomCategoryId = featuredCustomCategoryId?.ifBlank { Category.ALL_ID } ?: Category.ALL_ID,
        showFeaturedSection = showFeaturedSection,
        showNewArrivalsSection = showNewArrivalsSection,
        showSaleSection = showSaleSection,
        showRecentlyViewedSection = showRecentlyViewedSection,
        homeSections = homeSections.map { section ->
            HomeSectionSettings(
                id = section.id,
                title = section.title,
                kind = parseHomeSectionKind(section.kind),
                productIds = section.productIds,
                categoryId = section.categoryId,
                linkMode = parseHomeSectionLinkMode(section.linkMode),
                linkCategoryId = section.linkCategoryId,
                layout = parseHomeSectionLayout(section.layout),
                isVisible = section.isVisible,
                sortOrder = section.sortOrder
            )
        }
    )
}

private fun parseHomeSectionKind(raw: String): HomeSectionKind {
    return when (raw.lowercase()) {
        "featured" -> HomeSectionKind.FEATURED
        "new_arrivals", "newarrivals" -> HomeSectionKind.NEW_ARRIVALS
        "sale" -> HomeSectionKind.SALE
        "recently_viewed", "recentlyviewed" -> HomeSectionKind.RECENTLY_VIEWED
        "recommended" -> HomeSectionKind.RECOMMENDED
        "category" -> HomeSectionKind.CATEGORY
        else -> HomeSectionKind.MANUAL
    }
}

private fun parseHomeSectionLayout(raw: String): HomeSectionLayoutSetting {
    return when (raw.lowercase()) {
        "showcase" -> HomeSectionLayoutSetting.SHOWCASE
        else -> HomeSectionLayoutSetting.HORIZONTAL
    }
}

private fun parseHomeSectionLinkMode(raw: String): HomeSectionLinkMode {
    return when (raw.lowercase()) {
        "none" -> HomeSectionLinkMode.NONE
        "category" -> HomeSectionLinkMode.CATEGORY
        "new_arrivals", "newarrivals" -> HomeSectionLinkMode.NEW_ARRIVALS
        "sale" -> HomeSectionLinkMode.SALE
        else -> HomeSectionLinkMode.ALL
    }
}

@Serializable
internal data class HomeLiveDto(val url: String? = null, val title: String? = null) {
    fun toHomeLive(): mn.reflex.core.domain.model.HomeLive? {
        val link = url?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        return mn.reflex.core.domain.model.HomeLive(link, title?.trim()?.takeIf { it.isNotEmpty() })
    }
}
