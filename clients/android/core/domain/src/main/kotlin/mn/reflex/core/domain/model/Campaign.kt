package mn.reflex.core.domain.model

import java.util.UUID

data class Campaign(
    val id: String = UUID.randomUUID().toString(),
    val title: String,
    val subtitle: String? = null,
    val imageUrl: String,
    val videoUrl: String? = null,
    val ctaText: String? = null,        // Call-to-action button text
    val linkType: CampaignLinkType = CampaignLinkType.NONE,
    val linkId: String? = null,          // Category ID, Product ID, or Collection ID
    val externalUrl: String? = null,     // External link URL
    val isActive: Boolean = true,
    val sortOrder: Int = 0,
    val startDate: Long? = null,
    val endDate: Long? = null
) {
    companion object {
        /**
         * Sample campaigns for development/testing
         */
        val samples: List<Campaign> = listOf(
            Campaign(
                title = "Зуны Шинэ Цуглуулга",
                subtitle = "50% хүртэлх хямдрал",
                imageUrl = "https://images.unsplash.com/photo-1558618666-fcd25c85cd64?w=800&q=80",
                ctaText = "Үзэх",
                linkType = CampaignLinkType.CATEGORY,
                linkId = "new-arrivals",
                sortOrder = 0
            ),
            Campaign(
                title = "Арьсан Хүрэм",
                subtitle = "Өвлийн улиралд",
                imageUrl = "https://images.unsplash.com/photo-1551028719-00167b16eac5?w=800&q=80",
                ctaText = "Худалдаж авах",
                linkType = CampaignLinkType.CATEGORY,
                linkId = "outerwear",
                sortOrder = 1
            ),
            Campaign(
                title = "Үдэшлэгийн Хувцас",
                subtitle = "Онцгой үйл явдалд",
                imageUrl = "https://images.unsplash.com/photo-1595777457583-95e059d581b8?w=800&q=80",
                ctaText = "Сонгох",
                linkType = CampaignLinkType.CATEGORY,
                linkId = "dresses",
                sortOrder = 2
            )
        )
    }
}

enum class CampaignLinkType {
    CATEGORY,       // Link to a category
    PRODUCT,        // Link to a specific product
    COLLECTION,     // Link to a collection/filter
    EXTERNAL,       // External URL
    NONE            // No link
}
