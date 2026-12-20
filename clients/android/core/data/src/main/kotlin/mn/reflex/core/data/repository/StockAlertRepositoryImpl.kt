package mn.reflex.core.data.repository

import mn.reflex.core.data.backend.StockAlertApiClient
import mn.reflex.core.domain.model.ProductSize
import mn.reflex.core.domain.model.StockAlert
import mn.reflex.core.domain.repository.StockAlertRepository
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class StockAlertRepositoryImpl @Inject constructor(
    private val stockAlertApiClient: StockAlertApiClient
) : StockAlertRepository {

    override suspend fun createAlert(productId: String, size: ProductSize) =
        stockAlertApiClient.createAlert(productId, size.rawValue)

    override suspend fun deleteAlert(productId: String, size: ProductSize) =
        stockAlertApiClient.deleteAlert(productId, size.rawValue)

    override suspend fun fetchAlerts(): List<StockAlert> = stockAlertApiClient.fetchAlerts()
}
