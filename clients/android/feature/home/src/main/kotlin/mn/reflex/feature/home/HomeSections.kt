package mn.reflex.feature.home

import mn.reflex.core.domain.model.Category
import mn.reflex.core.domain.model.Coupon
import mn.reflex.core.domain.model.HomeCatalog
import mn.reflex.core.domain.model.Product
import mn.reflex.core.domain.model.uniquedWithCatalog

/** One entry in the home category tabs ("Бүгд", "Шинэ", then catalog categories). */
data class HomeCategoryTab(val id: String, val title: String)

/** Round category icon: the category image, else the first product photo in it. */
data class HomeCategoryCircle(val id: String, val name: String, val photoUrl: String?)

/**
 * Every product the home knows, like iOS `homeProductPool`: curated rails
 * first (so the admin's picks lead the feed), then the full catalog. Each
 * product shows its newest copy across home and catalog, which refresh on
 * different schedules (see [uniquedWithCatalog]).
 */
internal fun homeProductPool(home: HomeCatalog?, catalog: List<Product>): List<Product> {
    val curated = home?.let {
        it.featuredProducts +
            it.homeSections.filter { section -> section.isVisible }.sortedBy { section -> section.sortOrder }
                .flatMap { section -> section.products } +
            it.newArrivals +
            it.saleProducts
    }.orEmpty()
    return (curated + catalog).uniquedWithCatalog(catalog)
}

/** "Танд зориулсан": personal picks, then the pool, filtered by the selected tab. */
internal fun homeFeed(pool: List<Product>, personal: List<Product>, catalog: List<Product>, tabId: String): List<Product> {
    val feed = (personal + pool).uniquedWithCatalog(catalog)
    return when (tabId) {
        Category.ALL_ID -> feed
        Category.NEW_ARRIVALS_ID -> feed.filter { it.isNewArrival }
        else -> feed.filter { it.categoryId == tabId }
    }
}

/** Products whose sale end is still ahead, soonest first. Empty hides the flash rail. */
internal fun flashSaleProducts(pool: List<Product>, nowMillis: Long): List<Pair<Product, Long>> =
    pool.mapNotNull { product -> product.flashSaleEndMillis(nowMillis)?.let { product to it } }.sortedBy { it.second }

/**
 * The next moment Home must look again: the soonest coupon start or end, or
 * flash-sale end, after [nowMillis]. null when nothing is scheduled.
 */
internal fun nextTimeBoundary(coupons: List<Coupon>, flashEndsAtMillis: Long?, nowMillis: Long): Long? =
    (coupons.flatMap { listOfNotNull(it.startsAtMillis, it.endsAtMillis) } + listOfNotNull(flashEndsAtMillis))
        .filter { it > nowMillis }
        .minOrNull()

/** Catalog categories for the tabs and round icons, in admin order. */
internal fun catalogCategories(categories: List<Category>): List<Category> {
    val special = setOf(Category.ALL_ID, Category.NEW_ARRIVALS_ID, Category.SALE_ID)
    return categories.filter { it.id !in special }.sortedBy { it.sortOrder }
}

internal fun homeCategoryTabs(categories: List<Category>, hasNewArrivals: Boolean): List<HomeCategoryTab> =
    listOf(HomeCategoryTab(Category.ALL_ID, "Бүгд")) +
        listOfNotNull(HomeCategoryTab(Category.NEW_ARRIVALS_ID, "Шинэ").takeIf { hasNewArrivals }) +
        catalogCategories(categories).map { HomeCategoryTab(it.id, it.name.displayCase()) }

internal fun homeCategoryCircles(categories: List<Category>, pool: List<Product>): List<HomeCategoryCircle> =
    catalogCategories(categories).take(10).map { category ->
        val photo = category.imageUrl?.takeIf { it.isNotBlank() }
            ?: pool.firstOrNull { it.categoryId == category.id }?.primaryImage?.let { it.thumbnailUrl ?: it.url }
        HomeCategoryCircle(category.id, category.name.displayCase(), photo)
    }

/** Admin names arrive in caps ("ГАДУУР ХУВЦАС"); tabs and icons show "Гадуур Хувцас", like iOS. */
private fun String.displayCase(): String =
    lowercase().split(" ").joinToString(" ") { word -> word.replaceFirstChar { it.titlecase() } }

/** Photos to warm once home data lands: rail thumbnails and the cover images. */
data class HomeImagePrefetch(val thumbnails: List<String>, val covers: List<String>)

/**
 * Same picks as iOS ProductService.prefetchHomeImages: the first photo of
 * every rail product (thumbnail when there is one, at most 60) plus the
 * campaign and takeover images.
 */
internal fun homeImagePrefetch(catalog: HomeCatalog): HomeImagePrefetch = HomeImagePrefetch(
    thumbnails = catalog.allProducts
        .mapNotNull { product -> product.primaryImage?.let { it.thumbnailUrl ?: it.url } }
        .distinct()
        .take(60),
    covers = listOfNotNull(catalog.campaign?.imageUrl, catalog.takeover?.imageUrl)
)
