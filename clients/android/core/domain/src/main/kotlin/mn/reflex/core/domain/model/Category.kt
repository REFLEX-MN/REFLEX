package mn.reflex.core.domain.model

import java.util.UUID

data class Category(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val icon: String? = null,          // SF Symbol name or icon identifier
    val imageUrl: String? = null,
    val sortOrder: Int = 0
) {
    companion object {
        // Special category IDs
        const val ALL_ID = "all"
        const val NEW_ARRIVALS_ID = "new-arrivals"
        const val SALE_ID = "sale"

        /**
         * Predefined categories
         */
        val samples: List<Category> = listOf(
            Category(id = ALL_ID, name = "БҮГД", icon = "square.grid.2x2", sortOrder = 0),
            Category(id = NEW_ARRIVALS_ID, name = "ШИНЭ ИРСЭН", icon = "sparkles", sortOrder = 1),
            Category(id = SALE_ID, name = "ХЯМДРАЛ", icon = "tag", sortOrder = 2),
            Category(id = "dresses", name = "ДААШИНЗ", icon = "tshirt", sortOrder = 3),
            Category(id = "tops", name = "ДЭЭД ХЭСЭГ", icon = "tshirt", sortOrder = 4),
            Category(id = "bottoms", name = "ДООД ХЭСЭГ", icon = "figure.stand", sortOrder = 5),
            Category(id = "outerwear", name = "ГАДУУР ХУВЦАС", icon = "cloud.snow", sortOrder = 6),
            Category(id = "shoes", name = "ГУТАЛ", icon = "shoeprints.fill", sortOrder = 7),
            Category(id = "accessories", name = "АКСЕССУАР", icon = "bag", sortOrder = 8)
        )
    }
}
