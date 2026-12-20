package mn.reflex.core.domain.repository

import mn.reflex.core.domain.model.Address
import mn.reflex.core.domain.model.User

interface UserRepository {
    suspend fun getUser(userId: String): User?
    suspend fun updateUser(user: User)
    suspend fun getAddresses(userId: String): List<Address>
    suspend fun addAddress(userId: String, address: Address)
    suspend fun updateAddress(userId: String, address: Address)
    suspend fun deleteAddress(userId: String, addressId: String)
    suspend fun setDefaultAddress(userId: String, addressId: String)
}
