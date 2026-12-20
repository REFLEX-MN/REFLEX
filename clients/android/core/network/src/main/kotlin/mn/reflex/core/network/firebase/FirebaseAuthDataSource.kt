package mn.reflex.core.network.firebase

import android.app.Activity
import com.google.firebase.FirebaseException
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.FirebaseUser
import com.google.firebase.auth.PhoneAuthCredential
import com.google.firebase.auth.PhoneAuthOptions
import com.google.firebase.auth.PhoneAuthProvider
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.ListenerRegistration
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.tasks.await
import mn.reflex.core.common.normalizePhone
import mn.reflex.core.domain.model.User
import mn.reflex.core.domain.model.UserRole
import java.util.concurrent.TimeUnit
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class FirebaseAuthDataSource @Inject constructor(
    private val auth: FirebaseAuth,
    private val firestore: FirebaseFirestore
) {
    private var verificationId: String? = null
    private var resendingToken: PhoneAuthProvider.ForceResendingToken? = null
    private var verificationPhone: String? = null
    private var automaticCredential: PhoneAuthCredential? = null
    private var activeOtpRequestId = 0

    val authStateFlow: Flow<User?> = callbackFlow {
        var profileRegistration: ListenerRegistration? = null

        val listener = FirebaseAuth.AuthStateListener { firebaseAuth ->
            profileRegistration?.remove()
            profileRegistration = null

            val firebaseUser = firebaseAuth.currentUser
            if (firebaseUser != null) {
                val baseUser = firebaseUser.toBaseUser()
                trySend(baseUser)

                profileRegistration = firestore.collection("users")
                    .document(firebaseUser.uid)
                    .addSnapshotListener { snapshot, error ->
                        if (error != null || snapshot == null || !snapshot.exists()) return@addSnapshotListener
                        trySend(
                            buildAuthUserFromProfileData(
                                userId = firebaseUser.uid,
                                fallbackPhone = baseUser.phone,
                                data = snapshot.data
                            )
                        )
                    }
            } else {
                trySend(null)
            }
        }
        auth.addAuthStateListener(listener)
        awaitClose {
            profileRegistration?.remove()
            auth.removeAuthStateListener(listener)
        }
    }

    fun sendOtp(phone: String, activity: Activity, callback: (Boolean, String?, Boolean) -> Unit) {
        val normalizedPhone = "+976$phone"
        val requestId = ++activeOtpRequestId
        var automaticCompleted = false
        automaticCredential = null
        val builder = PhoneAuthOptions.newBuilder(auth)
            .setPhoneNumber(normalizedPhone)
            .setTimeout(60L, TimeUnit.SECONDS)
            .setActivity(activity)
            .setCallbacks(object : PhoneAuthProvider.OnVerificationStateChangedCallbacks() {
                override fun onVerificationCompleted(credential: PhoneAuthCredential) {
                    if (requestId != activeOtpRequestId) return
                    automaticCompleted = true
                    verificationPhone = normalizedPhone
                    automaticCredential = credential
                    callback(true, null, true)
                }

                override fun onVerificationFailed(e: FirebaseException) {
                    if (requestId != activeOtpRequestId) return
                    automaticCredential = null
                    callback(false, e.message, false)
                }

                override fun onCodeSent(id: String, token: PhoneAuthProvider.ForceResendingToken) {
                    if (requestId != activeOtpRequestId || automaticCompleted) return
                    verificationId = id
                    resendingToken = token
                    verificationPhone = normalizedPhone
                    callback(true, null, false)
                }
            })
        if (verificationPhone == normalizedPhone) {
            resendingToken?.let { builder.setForceResendingToken(it) }
        } else {
            resendingToken = null
            automaticCredential = null
        }
        PhoneAuthProvider.verifyPhoneNumber(builder.build())
    }

    suspend fun verifyOtp(phone: String, code: String): User {
        val id = verificationId ?: throw IllegalStateException("No verification ID")
        val credential = PhoneAuthProvider.getCredential(id, code)
        return signInWithCredential(phone, credential)
    }

    suspend fun verifyAutomaticOtp(phone: String): User =
        signInWithCredential(phone, takeAutomaticCredential(phone))

    private suspend fun signInWithCredential(phone: String, credential: PhoneAuthCredential): User {
        val result = auth.signInWithCredential(credential).await()
        val firebaseUser = result.user ?: throw IllegalStateException("Auth failed")

        val userDoc = firestore.collection("users").document(firebaseUser.uid)
        val snapshot = userDoc.get().await()

        return if (snapshot.exists()) {
            buildAuthUserFromProfileData(
                userId = firebaseUser.uid,
                fallbackPhone = phone,
                data = snapshot.data
            )
        } else {
            val user = User(id = firebaseUser.uid, phone = phone)
            userDoc.set(
                mapOf(
                    "phone" to phone,
                    "role" to "customer",
                    "createdAt" to com.google.firebase.firestore.FieldValue.serverTimestamp()
                )
            ).await()
            user
        }
    }

    suspend fun verifyCheckoutOtp(phone: String, code: String?): User {
        val verifiedUser = if (auth.currentUser == null) {
            if (code == null) verifyAutomaticOtp(phone) else verifyOtp(phone, code)
        } else {
            if (code == null) reauthenticateAutomaticOtp(phone) else reauthenticateOtp(phone, code)
        }
        check(auth.currentUser?.uid == verifiedUser.id) { "Authenticated user changed" }
        return verifiedUser
    }

    suspend fun reauthenticateOtp(phone: String, code: String): User {
        val id = verificationId ?: throw IllegalStateException("No verification ID")
        val firebaseUser = auth.currentUser ?: throw IllegalStateException("No authenticated user")
        val expectedUserId = firebaseUser.uid
        val credential = PhoneAuthProvider.getCredential(id, code)

        firebaseUser.reauthenticate(credential).await()
        val currentUser = auth.currentUser
            ?.takeIf { it.uid == expectedUserId }
            ?: throw IllegalStateException("Authenticated user changed")
        val snapshot = firestore.collection("users").document(expectedUserId).get().await()

        return buildAuthUserFromProfileData(
            userId = expectedUserId,
            fallbackPhone = currentUser.phoneNumber ?: phone,
            data = snapshot.data
        )
    }

    suspend fun reauthenticateAutomaticOtp(phone: String): User {
        val firebaseUser = auth.currentUser ?: throw IllegalStateException("No authenticated user")
        val expectedUserId = firebaseUser.uid
        firebaseUser.reauthenticate(takeAutomaticCredential(phone)).await()
        val currentUser = auth.currentUser
            ?.takeIf { it.uid == expectedUserId }
            ?: throw IllegalStateException("Authenticated user changed")
        val snapshot = firestore.collection("users").document(expectedUserId).get().await()

        return buildAuthUserFromProfileData(
            userId = expectedUserId,
            fallbackPhone = currentUser.phoneNumber ?: phone,
            data = snapshot.data
        )
    }

    private fun takeAutomaticCredential(phone: String): PhoneAuthCredential {
        if (verificationPhone != "+976$phone") {
            throw IllegalStateException("Automatic verification phone changed")
        }
        return automaticCredential
            ?.also { automaticCredential = null }
            ?: throw IllegalStateException("Automatic verification is not available")
    }

    suspend fun signOut() {
        auth.signOut()
    }

    suspend fun getCurrentUser(): User? {
        val firebaseUser = auth.currentUser ?: return null
        val baseUser = firebaseUser.toBaseUser()
        val snapshot = runCatching {
            firestore.collection("users").document(firebaseUser.uid).get().await()
        }.getOrNull()

        if (snapshot == null || !snapshot.exists()) return baseUser

        return buildAuthUserFromProfileData(
            userId = firebaseUser.uid,
            fallbackPhone = baseUser.phone,
            data = snapshot.data
        )
    }

    private fun FirebaseUser.toBaseUser(): User =
        User(
            id = uid,
            phone = phoneNumber.orEmpty().normalizePhone()
        )
}

internal fun buildAuthUserFromProfileData(
    userId: String,
    fallbackPhone: String,
    data: Map<String, Any?>?
): User {
    val fields = data.orEmpty()
    val profilePhone = SchemaCompat.string(fields, "phone")?.normalizePhone().orEmpty()
    return User(
        id = userId,
        phone = profilePhone.ifBlank { fallbackPhone.normalizePhone() },
        fullName = SchemaCompat.string(fields, "fullName", "name"),
        email = SchemaCompat.string(fields, "email"),
        avatarUrl = SchemaCompat.string(fields, "avatarUrl"),
        role = parseAuthRole(SchemaCompat.string(fields, "role"))
    )
}

private fun parseAuthRole(value: String?): UserRole =
    runCatching {
        UserRole.valueOf((value ?: UserRole.CUSTOMER.name).uppercase())
    }.getOrDefault(UserRole.CUSTOMER)
