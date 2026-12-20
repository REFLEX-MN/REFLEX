package mn.reflex.core.data.repository

import mn.reflex.core.domain.model.Address
import mn.reflex.core.domain.model.User
import mn.reflex.core.domain.repository.UserRepository
import mn.reflex.core.network.firebase.FirestoreUserDataSource
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class UserRepositoryImpl @Inject constructor(
    private val userDataSource: FirestoreUserDataSource
) : UserRepository {

    override suspend fun getUser(userId: String): User? = userDataSource.getUser(userId)

    override suspend fun updateUser(user: User) = userDataSource.updateUser(user)

    override suspend fun getAddresses(userId: String): List<Address> =
        userDataSource.getAddresses(userId)

    override suspend fun addAddress(userId: String, address: Address) {
        val addresses = userDataSource.getAddresses(userId).toMutableList()
        if (address.isDefault) {
            for (i in addresses.indices) {
                addresses[i] = addresses[i].copy(isDefault = false)
            }
        }
        addresses.add(address.copy(isDefault = address.isDefault || addresses.isEmpty()))
        userDataSource.updateAddresses(userId, addresses)
    }

    override suspend fun updateAddress(userId: String, address: Address) {
        val addresses = userDataSource.getAddresses(userId).toMutableList()
        val index = addresses.indexOfFirst { it.id == address.id }
        if (index >= 0) {
            if (address.isDefault) {
                for (i in addresses.indices) {
                    addresses[i] = addresses[i].copy(isDefault = addresses[i].id == address.id)
                }
            }
            addresses[index] = address
            userDataSource.updateAddresses(userId, addresses)
        }
    }

    override suspend fun deleteAddress(userId: String, addressId: String) {
        val addresses = userDataSource.getAddresses(userId)
            .filter { it.id != addressId }
            .let { remaining ->
                if (remaining.isNotEmpty() && remaining.none { it.isDefault }) {
                    remaining.toMutableList().also { it[0] = it[0].copy(isDefault = true) }
                } else {
                    remaining
                }
            }
        userDataSource.updateAddresses(userId, addresses)
    }

    override suspend fun setDefaultAddress(userId: String, addressId: String) {
        val addresses = userDataSource.getAddresses(userId).map {
            it.copy(isDefault = it.id == addressId)
        }
        userDataSource.updateAddresses(userId, addresses)
    }
}
