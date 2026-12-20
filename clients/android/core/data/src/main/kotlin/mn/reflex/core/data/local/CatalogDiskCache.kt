package mn.reflex.core.data.local

import android.content.Context
import dagger.hilt.android.qualifiers.ApplicationContext
import java.io.File
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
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

@Singleton
class CatalogDiskCache @Inject constructor(
    @ApplicationContext context: Context,
    @IoDispatcher private val ioDispatcher: CoroutineDispatcher
) {
    data class CacheEntry<T>(
        val value: T,
        val savedAtMillis: Long
    )

    private val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
        explicitNulls = false
    }
    private val homeFile = File(context.cacheDir, "reflex-catalog-home.v1.json")
    private val productsFile = File(context.cacheDir, "reflex-catalog-products.v1.json")
    private val categoriesFile = File(context.cacheDir, "reflex-catalog-categories.v1.json")
    private val campaignsFile = File(context.cacheDir, "reflex-catalog-campaigns.v1.json")

    suspend fun loadHomeCatalog(maxAgeMillis: Long): CacheEntry<HomeCatalog>? =
        readFresh(homeFile, maxAgeMillis) { raw ->
            val envelope = json.decodeFromString(HomeCatalogEnvelope.serializer(), raw)
            CacheEntry(envelope.catalog.toDomain(), envelope.savedAtMillis)
        }

    suspend fun saveHomeCatalog(catalog: HomeCatalog, savedAtMillis: Long = now()) {
        write(homeFile) { json.encodeToString(HomeCatalogEnvelope(savedAtMillis, catalog.toDto())) }
    }

    suspend fun loadProducts(maxAgeMillis: Long): CacheEntry<List<Product>>? =
        readFresh(productsFile, maxAgeMillis) { raw ->
            val envelope = json.decodeFromString(ProductListEnvelope.serializer(), raw)
            CacheEntry(envelope.products.map { it.toDomain() }, envelope.savedAtMillis)
        }

    suspend fun saveProducts(products: List<Product>, savedAtMillis: Long = now()) {
        write(productsFile) { json.encodeToString(ProductListEnvelope(savedAtMillis, products.map { it.toDto() })) }
    }

    suspend fun loadCategories(maxAgeMillis: Long): CacheEntry<List<Category>>? =
        readFresh(categoriesFile, maxAgeMillis) { raw ->
            val envelope = json.decodeFromString(CategoryListEnvelope.serializer(), raw)
            CacheEntry(envelope.categories.map { it.toDomain() }, envelope.savedAtMillis)
        }

    suspend fun saveCategories(categories: List<Category>, savedAtMillis: Long = now()) {
        write(categoriesFile) { json.encodeToString(CategoryListEnvelope(savedAtMillis, categories.map { it.toDto() })) }
    }

    suspend fun loadCampaigns(maxAgeMillis: Long): CacheEntry<List<Campaign>>? =
        readFresh(campaignsFile, maxAgeMillis) { raw ->
            val envelope = json.decodeFromString(CampaignListEnvelope.serializer(), raw)
            CacheEntry(envelope.campaigns.map { it.toDomain() }, envelope.savedAtMillis)
        }

    suspend fun saveCampaigns(campaigns: List<Campaign>, savedAtMillis: Long = now()) {
        write(campaignsFile) { json.encodeToString(CampaignListEnvelope(savedAtMillis, campaigns.map { it.toDto() })) }
    }

    private suspend fun <T> readFresh(
        file: File,
        maxAgeMillis: Long,
        decode: (String) -> CacheEntry<T>
    ): CacheEntry<T>? = withContext(ioDispatcher) {
        runCatching {
            if (!file.exists()) return@runCatching null
            val raw = file.readText()
            val entry = decode(raw)
            val isFresh = now() - entry.savedAtMillis < maxAgeMillis
            entry.takeIf { isFresh }
        }.getOrNull()
    }

    private suspend fun write(file: File, encode: () -> String) = withContext(ioDispatcher) {
        runCatching {
            val raw = encode()
            file.parentFile?.mkdirs()
            val tempFile = File(file.parentFile, "${file.name}.tmp")
            tempFile.writeText(raw)
            if (!tempFile.renameTo(file)) {
                file.writeText(raw)
                tempFile.delete()
            }
        }
    }

    private fun now(): Long = System.currentTimeMillis()
}

@Serializable
private data class HomeCatalogEnvelope(
    val savedAtMillis: Long,
    val catalog: HomeCatalogDto
)

@Serializable
private data class ProductListEnvelope(
    val savedAtMillis: Long,
    val products: List<ProductDto>
)

@Serializable
private data class CategoryListEnvelope(
    val savedAtMillis: Long,
    val categories: List<CategoryDto>
)

@Serializable
private data class CampaignListEnvelope(
    val savedAtMillis: Long,
    val campaigns: List<CampaignDto>
)

@Serializable
private data class HomeCatalogDto(
    val campaigns: List<CampaignDto> = emptyList(),
    val featuredProducts: List<ProductDto> = emptyList(),
    val newArrivals: List<ProductDto> = emptyList(),
    val saleProducts: List<ProductDto> = emptyList(),
    val homeSections: List<HomeCatalogSectionDto> = emptyList(),
    val categories: List<CategoryDto> = emptyList(),
    val homeSettings: HomeSettingsDto = HomeSettingsDto(),
    // v2.1 optional home fields (already validated at the API layer).
    val campaign: HomeCampaignDto? = null,
    val takeover: HomeTakeoverDto? = null
) {
    fun toDomain(): HomeCatalog = HomeCatalog(
        campaigns = campaigns.map { it.toDomain() },
        featuredProducts = featuredProducts.map { it.toDomain() },
        newArrivals = newArrivals.map { it.toDomain() },
        saleProducts = saleProducts.map { it.toDomain() },
        homeSections = homeSections.map { it.toDomain() },
        categories = categories.map { it.toDomain() },
        homeSettings = homeSettings.toDomain(),
        campaign = campaign?.toDomain(),
        takeover = takeover?.toDomain()
    )
}

private fun HomeCatalog.toDto(): HomeCatalogDto = HomeCatalogDto(
    campaigns = campaigns.map { it.toDto() },
    featuredProducts = featuredProducts.map { it.toDto() },
    newArrivals = newArrivals.map { it.toDto() },
    saleProducts = saleProducts.map { it.toDto() },
    homeSections = homeSections.map { it.toDto() },
    categories = categories.map { it.toDto() },
    homeSettings = homeSettings.toDto(),
    campaign = campaign?.toDto(),
    takeover = takeover?.toDto()
)

@Serializable
private data class HomeCampaignDto(
    val title: String,
    val kicker: String? = null,
    val imageUrl: String,
    // Optional so cache entries written before video support keep parsing.
    val videoUrl: String? = null,
    val deepLink: String? = null
) {
    fun toDomain(): HomeCampaign = HomeCampaign(
        title = title,
        kicker = kicker,
        imageUrl = imageUrl,
        videoUrl = videoUrl?.takeIf { it.isNotBlank() },
        deepLink = deepLink
    )
}

private fun HomeCampaign.toDto(): HomeCampaignDto = HomeCampaignDto(
    title = title,
    kicker = kicker,
    imageUrl = imageUrl,
    videoUrl = videoUrl,
    deepLink = deepLink
)

@Serializable
private data class HomeTakeoverDto(
    val title: String,
    val subtitle: String? = null,
    val imageUrl: String,
    // Optional so cache entries written before video support keep parsing.
    val videoUrl: String? = null,
    val deepLink: String? = null,
    val endsAtMillis: Long? = null
) {
    fun toDomain(): HomeTakeover = HomeTakeover(
        title = title,
        subtitle = subtitle,
        imageUrl = imageUrl,
        videoUrl = videoUrl?.takeIf { it.isNotBlank() },
        deepLink = deepLink,
        endsAtMillis = endsAtMillis
    )
}

private fun HomeTakeover.toDto(): HomeTakeoverDto = HomeTakeoverDto(
    title = title,
    subtitle = subtitle,
    imageUrl = imageUrl,
    videoUrl = videoUrl,
    deepLink = deepLink,
    endsAtMillis = endsAtMillis
)

@Serializable
private data class ProductDto(
    val id: String,
    val name: String,
    val description: String,
    val price: Long,
    val salePrice: Long? = null,
    val images: List<ProductImageDto> = emptyList(),
    val videoUrl: String? = null,
    val colors: List<String> = emptyList(),
    val sizes: List<String> = emptyList(),
    val stock: Map<String, Int>? = null,
    val isFeatured: Boolean = false,
    val isNewArrival: Boolean = false,
    val categoryId: String? = null,
    val externalUrl: String? = null,
    val ratingAvg: Double? = null,
    val ratingCount: Int = 0,
    val soldCount: Int = 0,
    val saleEndsAtMillis: Long? = null,
    val updatedAtMillis: Long? = null,
    val createdAt: Long = 0L
) {
    fun toDomain(): Product = Product(
        id = id,
        name = name,
        description = description,
        price = price,
        salePrice = salePrice,
        images = images.map { it.toDomain() },
        // Defensive: entries written by older app versions may carry blanks.
        videoUrl = videoUrl?.takeIf { it.isNotBlank() },
        colors = colors,
        sizes = sizes.mapNotNull(ProductSize::fromRaw),
        stock = stock?.mapNotNull { (size, count) ->
            ProductSize.fromRaw(size)?.let { it to count }
        }?.toMap(),
        isFeatured = isFeatured,
        isNewArrival = isNewArrival,
        categoryId = categoryId,
        externalUrl = externalUrl,
        ratingAvg = ratingAvg,
        ratingCount = ratingCount,
        soldCount = soldCount,
        saleEndsAtMillis = saleEndsAtMillis,
        updatedAtMillis = updatedAtMillis,
        createdAt = createdAt
    )
}

private fun Product.toDto(): ProductDto = ProductDto(
    id = id,
    name = name,
    description = description,
    price = price,
    salePrice = salePrice,
    images = images.map { it.toDto() },
    videoUrl = videoUrl,
    colors = colors,
    sizes = sizes.map { it.rawValue },
    stock = stock?.mapKeys { (size, _) -> size.rawValue },
    isFeatured = isFeatured,
    isNewArrival = isNewArrival,
    categoryId = categoryId,
    externalUrl = externalUrl,
    ratingAvg = ratingAvg,
    ratingCount = ratingCount,
    soldCount = soldCount,
    saleEndsAtMillis = saleEndsAtMillis,
    updatedAtMillis = updatedAtMillis,
    createdAt = createdAt
)

@Serializable
private data class ProductImageDto(
    val id: String,
    val url: String,
    val thumbnailUrl: String? = null,
    val color: String? = null,
    val isVideo: Boolean = false,
    val sortOrder: Int = 0
) {
    fun toDomain(): ProductImage = ProductImage(
        id = id,
        url = url,
        thumbnailUrl = thumbnailUrl,
        color = color,
        isVideo = isVideo,
        sortOrder = sortOrder
    )
}

private fun ProductImage.toDto(): ProductImageDto = ProductImageDto(
    id = id,
    url = url,
    thumbnailUrl = thumbnailUrl,
    color = color,
    isVideo = isVideo,
    sortOrder = sortOrder
)

@Serializable
private data class CategoryDto(
    val id: String,
    val name: String,
    val icon: String? = null,
    val imageUrl: String? = null,
    val sortOrder: Int = 0
) {
    fun toDomain(): Category = Category(
        id = id,
        name = name,
        icon = icon,
        imageUrl = imageUrl,
        sortOrder = sortOrder
    )
}

private fun Category.toDto(): CategoryDto = CategoryDto(
    id = id,
    name = name,
    icon = icon,
    imageUrl = imageUrl,
    sortOrder = sortOrder
)

@Serializable
private data class CampaignDto(
    val id: String,
    val title: String,
    val subtitle: String? = null,
    val imageUrl: String,
    val videoUrl: String? = null,
    val ctaText: String? = null,
    val linkType: String = CampaignLinkType.NONE.name,
    val linkId: String? = null,
    val externalUrl: String? = null,
    val isActive: Boolean = true,
    val sortOrder: Int = 0,
    val startDate: Long? = null,
    val endDate: Long? = null
) {
    fun toDomain(): Campaign = Campaign(
        id = id,
        title = title,
        subtitle = subtitle,
        imageUrl = imageUrl,
        videoUrl = videoUrl?.takeIf { it.isNotBlank() },
        ctaText = ctaText,
        linkType = enumValue(linkType, CampaignLinkType.NONE),
        linkId = linkId,
        externalUrl = externalUrl,
        isActive = isActive,
        sortOrder = sortOrder,
        startDate = startDate,
        endDate = endDate
    )
}

private fun Campaign.toDto(): CampaignDto = CampaignDto(
    id = id,
    title = title,
    subtitle = subtitle,
    imageUrl = imageUrl,
    videoUrl = videoUrl,
    ctaText = ctaText,
    linkType = linkType.name,
    linkId = linkId,
    externalUrl = externalUrl,
    isActive = isActive,
    sortOrder = sortOrder,
    startDate = startDate,
    endDate = endDate
)

@Serializable
private data class HomeCatalogSectionDto(
    val id: String,
    val title: String,
    val kind: String = HomeSectionKind.MANUAL.name,
    val productIds: List<String> = emptyList(),
    val categoryId: String? = null,
    val linkMode: String = HomeSectionLinkMode.ALL.name,
    val linkCategoryId: String? = null,
    val layout: String = HomeSectionLayoutSetting.HORIZONTAL.name,
    val isVisible: Boolean = true,
    val sortOrder: Int = 0,
    val products: List<ProductDto> = emptyList()
) {
    fun toDomain(): HomeCatalogSection = HomeCatalogSection(
        id = id,
        title = title,
        kind = enumValue(kind, HomeSectionKind.MANUAL),
        productIds = productIds,
        categoryId = categoryId,
        linkMode = enumValue(linkMode, HomeSectionLinkMode.ALL),
        linkCategoryId = linkCategoryId,
        layout = enumValue(layout, HomeSectionLayoutSetting.HORIZONTAL),
        isVisible = isVisible,
        sortOrder = sortOrder,
        products = products.map { it.toDomain() }
    )
}

private fun HomeCatalogSection.toDto(): HomeCatalogSectionDto = HomeCatalogSectionDto(
    id = id,
    title = title,
    kind = kind.name,
    productIds = productIds,
    categoryId = categoryId,
    linkMode = linkMode.name,
    linkCategoryId = linkCategoryId,
    layout = layout.name,
    isVisible = isVisible,
    sortOrder = sortOrder,
    products = products.map { it.toDto() }
)

@Serializable
private data class HomeSettingsDto(
    val featuredHeader: String = "Трэнд",
    val featuredProductIds: List<String> = emptyList(),
    val featuredLinkMode: String = FeaturedLinkMode.SAME_AS_HERO.name,
    val featuredHeroCampaignId: String? = null,
    val featuredCustomCategoryId: String = Category.ALL_ID,
    val showFeaturedSection: Boolean = true,
    val showNewArrivalsSection: Boolean = true,
    val showSaleSection: Boolean = true,
    val showRecentlyViewedSection: Boolean = true,
    val homeSections: List<HomeSectionSettingsDto> = emptyList()
) {
    fun toDomain(): HomeSettings = HomeSettings(
        featuredHeader = featuredHeader,
        featuredProductIds = featuredProductIds,
        featuredLinkMode = enumValue(featuredLinkMode, FeaturedLinkMode.SAME_AS_HERO),
        featuredHeroCampaignId = featuredHeroCampaignId,
        featuredCustomCategoryId = featuredCustomCategoryId,
        showFeaturedSection = showFeaturedSection,
        showNewArrivalsSection = showNewArrivalsSection,
        showSaleSection = showSaleSection,
        showRecentlyViewedSection = showRecentlyViewedSection,
        homeSections = homeSections.map { it.toDomain() }
    )
}

private fun HomeSettings.toDto(): HomeSettingsDto = HomeSettingsDto(
    featuredHeader = featuredHeader,
    featuredProductIds = featuredProductIds,
    featuredLinkMode = featuredLinkMode.name,
    featuredHeroCampaignId = featuredHeroCampaignId,
    featuredCustomCategoryId = featuredCustomCategoryId,
    showFeaturedSection = showFeaturedSection,
    showNewArrivalsSection = showNewArrivalsSection,
    showSaleSection = showSaleSection,
    showRecentlyViewedSection = showRecentlyViewedSection,
    homeSections = homeSections.map { it.toDto() }
)

@Serializable
private data class HomeSectionSettingsDto(
    val id: String,
    val title: String,
    val kind: String = HomeSectionKind.MANUAL.name,
    val productIds: List<String> = emptyList(),
    val categoryId: String? = null,
    val linkMode: String = HomeSectionLinkMode.ALL.name,
    val linkCategoryId: String? = null,
    val layout: String = HomeSectionLayoutSetting.HORIZONTAL.name,
    val isVisible: Boolean = true,
    val sortOrder: Int = 0
) {
    fun toDomain(): HomeSectionSettings = HomeSectionSettings(
        id = id,
        title = title,
        kind = enumValue(kind, HomeSectionKind.MANUAL),
        productIds = productIds,
        categoryId = categoryId,
        linkMode = enumValue(linkMode, HomeSectionLinkMode.ALL),
        linkCategoryId = linkCategoryId,
        layout = enumValue(layout, HomeSectionLayoutSetting.HORIZONTAL),
        isVisible = isVisible,
        sortOrder = sortOrder
    )
}

private fun HomeSectionSettings.toDto(): HomeSectionSettingsDto = HomeSectionSettingsDto(
    id = id,
    title = title,
    kind = kind.name,
    productIds = productIds,
    categoryId = categoryId,
    linkMode = linkMode.name,
    linkCategoryId = linkCategoryId,
    layout = layout.name,
    isVisible = isVisible,
    sortOrder = sortOrder
)

private inline fun <reified T : Enum<T>> enumValue(raw: String, fallback: T): T =
    runCatching { enumValueOf<T>(raw) }.getOrDefault(fallback)
