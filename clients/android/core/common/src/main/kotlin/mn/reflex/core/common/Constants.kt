package mn.reflex.core.common

object Constants {
    const val DELIVERY_FEE: Long = 6000L
    const val QPAY_TIMEOUT_MS: Long = 15 * 60 * 1000L // 15 minutes
    const val QPAY_INITIAL_POLL_INTERVAL_MS: Long = 1000L
    const val QPAY_MAX_POLL_INTERVAL_MS: Long = 3000L
    const val QPAY_BACKOFF_MULTIPLIER: Double = 1.2
    const val OTP_RESEND_INTERVAL_SECONDS: Int = 60
    const val OTP_LENGTH: Int = 6
    const val PHONE_LENGTH: Int = 8
    const val PHONE_COUNTRY_CODE: String = "+976"
    const val PHONE_VERIFICATION_TRUST_WINDOW_DAYS: Long = 60L
    const val PHONE_VERIFICATION_TRUST_WINDOW_MS: Long = PHONE_VERIFICATION_TRUST_WINDOW_DAYS * 24L * 60L * 60L * 1000L
    const val MAX_CART_QUANTITY: Int = 10
    const val SEARCH_DEBOUNCE_MS: Long = 300L
    const val MAX_RECENTLY_VIEWED: Int = 15
    const val MAX_SEARCH_HISTORY: Int = 10
}
