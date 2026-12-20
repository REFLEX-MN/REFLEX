package mn.reflex.core.domain.repository

import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.model.StockAlert

/** Back-in-stock alerts (auth required); productId is the backend string id. */
interface StockAlertRepository {
    suspend fun createAlert(productId: String, size: ProductSize)
    suspend fun deleteAlert(productId: String, size: ProductSize)
    suspend fun fetchAlerts(): List<StockAlert>
}
