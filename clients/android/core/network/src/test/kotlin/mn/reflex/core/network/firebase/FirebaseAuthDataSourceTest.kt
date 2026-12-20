package mn.reflex.core.network.firebase

import mn.reflex.core.domain.model.UserRole
import org.junit.Assert.assertEquals
import org.junit.Test
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.FirebaseUser
import com.google.firebase.firestore.FirebaseFirestore
import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.every
import io.mockk.mockk
import io.mockk.spyk
import kotlinx.coroutines.test.runTest
import mn.reflex.core.domain.model.User
import org.junit.Assert.assertTrue

class FirebaseAuthDataSourceTest {

    @Test
    fun `checkout signs in guests and reauthenticates existing users for typed and automatic codes`() = runTest {
        for (signedIn in listOf(false, true)) {
            for (automatic in listOf(false, true)) {
                val auth = mockk<FirebaseAuth>()
                val firebaseUser = mockk<FirebaseUser>()
                every { firebaseUser.uid } returns "verified-user"
                var current: FirebaseUser? = if (signedIn) firebaseUser else null
                every { auth.currentUser } answers { current }
                val source = spyk(FirebaseAuthDataSource(auth, mockk<FirebaseFirestore>()))
                val user = User(id = "verified-user", phone = "99112233")
                coEvery { source.verifyOtp(any(), any()) } coAnswers { current = firebaseUser; user }
                coEvery { source.verifyAutomaticOtp(any()) } coAnswers { current = firebaseUser; user }
                coEvery { source.reauthenticateOtp(any(), any()) } returns user
                coEvery { source.reauthenticateAutomaticOtp(any()) } returns user
                assertEquals(user, source.verifyCheckoutOtp("99112233", if (automatic) null else "123456"))
                coVerify(exactly = if (!signedIn && !automatic) 1 else 0) { source.verifyOtp(any(), any()) }
                coVerify(exactly = if (!signedIn && automatic) 1 else 0) { source.verifyAutomaticOtp(any()) }
                coVerify(exactly = if (signedIn && !automatic) 1 else 0) { source.reauthenticateOtp(any(), any()) }
                coVerify(exactly = if (signedIn && automatic) 1 else 0) { source.reauthenticateAutomaticOtp(any()) }
            }
        }
    }

    @Test
    fun `failed reauthentication never falls back to another account sign in`() = runTest {
        val auth = mockk<FirebaseAuth>()
        every { auth.currentUser } returns mockk<FirebaseUser>()
        val source = spyk(FirebaseAuthDataSource(auth, mockk<FirebaseFirestore>()))
        coEvery { source.reauthenticateOtp(any(), any()) } throws IllegalStateException("wrong account")
        val result = runCatching { source.verifyCheckoutOtp("99112233", "123456") }
        assertTrue(result.isFailure)
        coVerify(exactly = 0) { source.verifyOtp(any(), any()) }
    }

    @Test
    fun `account switch during verification is rejected`() = runTest {
        val auth = mockk<FirebaseAuth>()
        val switchedUser = mockk<FirebaseUser>()
        every { switchedUser.uid } returns "other-user"
        every { auth.currentUser } returns switchedUser
        val source = spyk(FirebaseAuthDataSource(auth, mockk<FirebaseFirestore>()))
        coEvery { source.reauthenticateOtp(any(), any()) } returns User(id = "verified-user", phone = "99112233")
        assertTrue(runCatching { source.verifyCheckoutOtp("99112233", "123456") }.isFailure)
    }

    @Test
    fun `profile data keeps saved name email avatar and normalizes phone`() {
        val user = buildAuthUserFromProfileData(
            userId = "user-1",
            fallbackPhone = "99112233",
            data = mapOf(
                "phone" to "+97688112233",
                "fullName" to "Нэр",
                "email" to "user@example.com",
                "avatarUrl" to "https://example.com/avatar.jpg",
                "role" to "customer"
            )
        )

        assertEquals("user-1", user.id)
        assertEquals("88112233", user.phone)
        assertEquals("Нэр", user.fullName)
        assertEquals("user@example.com", user.email)
        assertEquals("https://example.com/avatar.jpg", user.avatarUrl)
        assertEquals(UserRole.CUSTOMER, user.role)
    }

    @Test
    fun `profile data falls back to auth phone when saved phone is missing`() {
        val user = buildAuthUserFromProfileData(
            userId = "user-2",
            fallbackPhone = "+97699112233",
            data = mapOf(
                "name" to "Saved Name",
                "role" to "staff"
            )
        )

        assertEquals("99112233", user.phone)
        assertEquals("Saved Name", user.fullName)
        assertEquals(UserRole.STAFF, user.role)
    }

    @Test
    fun `profile data falls back to customer role for bad role values`() {
        val user = buildAuthUserFromProfileData(
            userId = "user-3",
            fallbackPhone = "99112233",
            data = mapOf("role" to "owner")
        )

        assertEquals(UserRole.CUSTOMER, user.role)
    }
}
