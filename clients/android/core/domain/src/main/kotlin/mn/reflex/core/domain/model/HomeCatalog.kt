package mn.reflex.core.domain.model

data class HomeCatalog(
    val campaigns: List<Campaign> = emptyList(),
    val featuredProducts: List<Product> = emptyList(),
    val newArrivals: List<Product> = emptyList(),
    val saleProducts: List<Product> = emptyList(),
    val homeSections: List<HomeCatalogSection> = emptyList(),
    val categories: List<Category> = emptyList(),
    val homeSettings: HomeSettings = HomeSettings(),
    // v2.1 home fields; both optional and absent from older backends.
    val campaign: HomeCampaign? = null,
    val takeover: HomeTakeover? = null,
    val live: HomeLive? = null
) {
    val allProducts: List<Product>
        get() = uniqueProducts(
            featuredProducts +
                newArrivals +
                saleProducts +
                homeSections.flatMap { it.products }
        )

    private fun uniqueProducts(products: List<Product>): List<Product> {
        val seen = mutableSetOf<String>()
        return products.filter { product -> seen.add(product.id) }
    }
}

/**
 * v2.1 home campaign cover ("campaign" home field). Only constructed when the
 * payload carries a non-blank title and image; the cover block hides otherwise.
 * A non-null [videoUrl] renders the cover as a muted looping video with
 * [imageUrl] as its poster/fallback.
 */
data class HomeCampaign(
    val title: String,
    val kicker: String? = null,
    val imageUrl: String,
    val videoUrl: String? = null,
    val deepLink: String? = null
)

/**
 * v2.1 full-screen event takeover ("takeover" home field). Only constructed
 * when the payload is active and carries a non-blank title and image; normal
 * home stays reachable by scrolling below the cover. A non-null [videoUrl]
 * renders the cover as a muted looping video with [imageUrl] as its
 * poster/fallback.
 */
data class HomeTakeover(
    val title: String,
    val subtitle: String? = null,
    val imageUrl: String,
    val videoUrl: String? = null,
    val deepLink: String? = null,
    val endsAtMillis: Long? = null
)

data class HomeCatalogSection(
    val id: String,
    val title: String,
    val kind: HomeSectionKind = HomeSectionKind.MANUAL,
    val productIds: List<String> = emptyList(),
    val categoryId: String? = null,
    val linkMode: HomeSectionLinkMode = HomeSectionLinkMode.ALL,
    val linkCategoryId: String? = null,
    val layout: HomeSectionLayoutSetting = HomeSectionLayoutSetting.HORIZONTAL,
    val isVisible: Boolean = true,
    val sortOrder: Int = 0,
    val products: List<Product> = emptyList()
)

/** Optional live stream entry supplied by the home catalog. */
data class HomeLive(val url: String, val title: String? = null)
