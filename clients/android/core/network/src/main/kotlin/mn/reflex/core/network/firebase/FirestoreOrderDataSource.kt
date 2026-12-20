package mn.reflex.core.network.firebase

import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.Query
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.tasks.await
import mn.reflex.core.common.StorefrontInfo
import mn.reflex.core.common.normalizePhone
import mn.reflex.core.domain.model.DeliveryOption
import mn.reflex.core.domain.model.Order
import mn.reflex.core.domain.model.OrderItem
import mn.reflex.core.domain.model.OrderStatus
import mn.reflex.core.domain.model.PaymentStatus
import mn.reflex.core.domain.model.ProductSize
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class FirestoreOrderDataSource @Inject constructor(
    private val firestore: FirebaseFirestore
) {
    fun getOrdersByUser(userId: String): Flow<List<Order>> = callbackFlow {
        val registration = firestore.collection("orders")
            .whereEqualTo("userId", userId)
            .orderBy("createdAt", Query.Direction.DESCENDING)
            .addSnapshotListener { snapshot, error ->
                if (error != null) {
                    close(error)
                    return@addSnapshotListener
                }

                val orders = snapshot?.documents?.mapNotNull { doc ->
                    FirestoreOrderMapper.toOrder(doc.id, doc.data ?: emptyMap<String, Any?>())
                }.orEmpty()
                trySend(orders)
            }
        awaitClose { registration.remove() }
    }

    suspend fun getOrder(orderId: String): Order? {
        val doc = firestore.collection("orders").document(orderId).get().await()
        return FirestoreOrderMapper.toOrder(doc.id, doc.data ?: emptyMap<String, Any?>())
    }

    fun listenToOrder(orderId: String): Flow<Order?> = callbackFlow {
        val registration = firestore.collection("orders").document(orderId)
            .addSnapshotListener { snapshot, error ->
                if (error != null) {
                    close(error)
                    return@addSnapshotListener
                }
                val order = snapshot?.let { doc ->
                    FirestoreOrderMapper.toOrder(doc.id, doc.data ?: emptyMap<String, Any?>())
                }
                trySend(order)
            }
        awaitClose { registration.remove() }
    }
}

internal object FirestoreOrderMapper {
    fun toOrder(id: String, data: Map<String, Any?>): Order? {
        val phone = SchemaCompat.string(data, "phone").orEmpty()
        val items = parseItems(data)
        val subtotal = SchemaCompat.long(data, "subtotal") ?: items.sumOf { it.totalPrice }
        val total = SchemaCompat.long(data, "total") ?: subtotal
        val deliveryFee = SchemaCompat.long(data, "deliveryFee") ?: (total - subtotal).coerceAtLeast(0L)
        val deliveryAddress = SchemaCompat.addressString(data, "address", "deliveryAddress")

        return Order(
            id = id,
            userId = SchemaCompat.string(data, "userId"),
            phone = phone.takeIf { it.isNotBlank() }?.normalizePhone().orEmpty(),
            items = items,
            deliveryOption = parseDeliveryOption(SchemaCompat.string(data, "deliveryOption"), deliveryAddress),
            deliveryAddress = deliveryAddress,
            notes = SchemaCompat.string(data, "notes"),
            subtotal = subtotal,
            deliveryFee = deliveryFee,
            total = total,
            status = parseOrderStatus(SchemaCompat.string(data, "status")),
            paymentStatus = parsePaymentStatus(SchemaCompat.string(data, "paymentStatus")),
            paymentMethod = SchemaCompat.string(data, "paymentMethod") ?: "qpay",
            createdAt = SchemaCompat.epochMillis(data, "createdAt"),
            updatedAt = SchemaCompat.epochMillis(data, "updatedAt"),
            customerArchivedAt = SchemaCompat.epochMillisOrNull(data, "customerArchivedAt"),
            deliveryStatusExternal = SchemaCompat.string(data, "deliveryStatusExternal"),
            deliveryStatusSource = SchemaCompat.string(data, "deliveryStatusSource")
        )
    }

    private fun parseItems(data: Map<String, Any?>): List<OrderItem> {
        val items = SchemaCompat.mapList(data, "items")
        return items.mapNotNull { item ->
            val productId = SchemaCompat.string(item, "productId") ?: return@mapNotNull null
            val sizeValue = SchemaCompat.string(item, "size") ?: return@mapNotNull null
            val size = ProductSize.fromRaw(sizeValue) ?: return@mapNotNull null
            val unitPrice = SchemaCompat.long(item, "price", "unitPrice") ?: return@mapNotNull null
            val quantity = SchemaCompat.long(item, "quantity")?.toInt() ?: 1

            OrderItem(
                productId = productId,
                productName = SchemaCompat.string(item, "productName") ?: "",
                productImageUrl = SchemaCompat.string(item, "productImageUrl", "imageUrl", "imageURL"),
                size = size,
                color = SchemaCompat.string(item, "color"),
                unitPrice = unitPrice,
                quantity = quantity
            )
        }
    }

    private fun parseDeliveryOption(value: String?, address: String?): DeliveryOption {
        val normalized = value?.trim()?.lowercase()
        if (normalized == DeliveryOption.PICKUP.name.lowercase()) return DeliveryOption.PICKUP
        if (normalized == DeliveryOption.DELIVERY.name.lowercase()) return DeliveryOption.DELIVERY
        if (address?.contains(StorefrontInfo.PICKUP_LABEL, ignoreCase = true) == true) {
            return DeliveryOption.PICKUP
        }
        return runCatching {
            DeliveryOption.valueOf((value ?: DeliveryOption.DELIVERY.name).uppercase())
        }.getOrDefault(DeliveryOption.DELIVERY)
    }

    private fun parseOrderStatus(value: String?): OrderStatus {
        return runCatching {
            OrderStatus.valueOf((value ?: OrderStatus.PENDING.name).uppercase())
        }.getOrDefault(OrderStatus.PENDING)
    }

    private fun parsePaymentStatus(value: String?): PaymentStatus {
        return runCatching {
            PaymentStatus.valueOf((value ?: PaymentStatus.PENDING.name).uppercase())
        }.getOrDefault(PaymentStatus.PENDING)
    }
}
