package mn.reflex.core.domain.model

data class HomeSettings(
    val featuredHeader: String = "Трэнд",
    val featuredProductIds: List<String> = emptyList(),
    val featuredLinkMode: FeaturedLinkMode = FeaturedLinkMode.SAME_AS_HERO,
    val featuredHeroCampaignId: String? = null,
    val featuredCustomCategoryId: String = Category.ALL_ID,
    val showFeaturedSection: Boolean = true,
    val showNewArrivalsSection: Boolean = true,
    val showSaleSection: Boolean = true,
    val showRecentlyViewedSection: Boolean = true,
    val homeSections: List<HomeSectionSettings> = emptyList()
)

enum class FeaturedLinkMode {
    SAME_AS_HERO,
    CUSTOM
}

data class HomeSectionSettings(
    val id: String,
    val title: String,
    val kind: HomeSectionKind = HomeSectionKind.MANUAL,
    val productIds: List<String> = emptyList(),
    val categoryId: String? = null,
    val linkMode: HomeSectionLinkMode = HomeSectionLinkMode.ALL,
    val linkCategoryId: String? = null,
    val layout: HomeSectionLayoutSetting = HomeSectionLayoutSetting.HORIZONTAL,
    val isVisible: Boolean = true,
    val sortOrder: Int = 0
)

enum class HomeSectionKind {
    MANUAL,
    FEATURED,
    NEW_ARRIVALS,
    SALE,
    RECENTLY_VIEWED,
    RECOMMENDED,
    CATEGORY
}

enum class HomeSectionLayoutSetting {
    HORIZONTAL,
    SHOWCASE
}

enum class HomeSectionLinkMode {
    NONE,
    ALL,
    CATEGORY,
    NEW_ARRIVALS,
    SALE
}
