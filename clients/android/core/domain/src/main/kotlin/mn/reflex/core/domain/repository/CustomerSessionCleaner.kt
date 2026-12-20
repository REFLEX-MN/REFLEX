package mn.reflex.core.domain.repository

interface CustomerSessionCleaner {
    suspend fun onCustomerSignedOut()
    suspend fun onCustomerAccountDeleted()
}
