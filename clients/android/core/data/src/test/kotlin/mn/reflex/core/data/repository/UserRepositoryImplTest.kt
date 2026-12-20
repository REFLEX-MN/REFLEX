package mn.reflex.core.data.repository

import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.mockk
import kotlinx.coroutines.test.runTest
import mn.reflex.core.domain.model.Address
import mn.reflex.core.network.firebase.FirestoreUserDataSource
import org.junit.Test

class UserRepositoryImplTest {

    @Test
    fun `addAddress marks first address as default`() = runTest {
        val userDataSource = mockk<FirestoreUserDataSource>()
        val repository = UserRepositoryImpl(userDataSource)
        val address = Address(id = "first", fullName = "First", isDefault = false)

        coEvery { userDataSource.getAddresses("user-1") } returns emptyList()
        coEvery { userDataSource.updateAddresses("user-1", any()) } returns Unit

        repository.addAddress("user-1", address)

        coVerify {
            userDataSource.updateAddresses("user-1", listOf(address.copy(isDefault = true)))
        }
    }

    @Test
    fun `deleteAddress promotes first remaining address when default is deleted`() = runTest {
        val userDataSource = mockk<FirestoreUserDataSource>()
        val repository = UserRepositoryImpl(userDataSource)
        val defaultAddress = Address(id = "default", fullName = "Default", isDefault = true)
        val remainingAddress = Address(id = "remaining", fullName = "Remaining", isDefault = false)

        coEvery { userDataSource.getAddresses("user-1") } returns listOf(defaultAddress, remainingAddress)
        coEvery { userDataSource.updateAddresses("user-1", any()) } returns Unit

        repository.deleteAddress("user-1", "default")

        coVerify {
            userDataSource.updateAddresses(
                "user-1",
                listOf(remainingAddress.copy(isDefault = true))
            )
        }
    }

    @Test
    fun `deleteAddress preserves existing default when deleting non-default address`() = runTest {
        val userDataSource = mockk<FirestoreUserDataSource>()
        val repository = UserRepositoryImpl(userDataSource)
        val defaultAddress = Address(id = "default", fullName = "Default", isDefault = true)
        val secondaryAddress = Address(id = "secondary", fullName = "Secondary", isDefault = false)

        coEvery { userDataSource.getAddresses("user-1") } returns listOf(defaultAddress, secondaryAddress)
        coEvery { userDataSource.updateAddresses("user-1", any()) } returns Unit

        repository.deleteAddress("user-1", "secondary")

        coVerify {
            userDataSource.updateAddresses("user-1", listOf(defaultAddress))
        }
    }
}
