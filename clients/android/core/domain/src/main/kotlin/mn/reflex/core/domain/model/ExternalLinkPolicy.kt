package mn.reflex.core.domain.model

import java.net.URI
import java.util.Locale

sealed interface ExternalLinkValidationResult {
    data class Allowed(
        val uri: String,
        val packageName: String? = null
    ) : ExternalLinkValidationResult

    data class Rejected(
        val reason: RejectedReason
    ) : ExternalLinkValidationResult
}

enum class RejectedReason {
    BLANK,
    INVALID_URI,
    UNSUPPORTED_SCHEME,
    HOST_NOT_ALLOWED,
    PACKAGE_NOT_ALLOWED
}

object ExternalLinkPolicy {
    private val campaignWebSchemes = setOf("http", "https")
    private val blockedWebSchemes = setOf("http", "https")
    private val allowedBankSchemes = setOf(
        "ardapp",
        "arigbank",
        "bogdbank",
        "capitronbank",
        "ckbank",
        "golomt",
        "golomtbank",
        "happypay",
        "hipay",
        "khanbank",
        "mbank",
        "monpay",
        "mostmoney",
        "nibank",
        "pocket",
        "qpay",
        "qpaywallet",
        "socialpay",
        "statebank",
        "tdb",
        "tdbbank",
        "tdbmbank",
        "tdbonline",
        "toki",
        "transbank",
        "xacbank"
    )

    fun validateCampaignLink(url: String?): ExternalLinkValidationResult {
        val normalized = url?.trim().orEmpty()
        if (normalized.isBlank()) return ExternalLinkValidationResult.Rejected(RejectedReason.BLANK)

        val uri = parse(normalized) ?: return ExternalLinkValidationResult.Rejected(RejectedReason.INVALID_URI)
        val scheme = uri.scheme?.lowercase(Locale.ROOT)
        if (scheme !in campaignWebSchemes) {
            return ExternalLinkValidationResult.Rejected(RejectedReason.UNSUPPORTED_SCHEME)
        }
        if (uri.host.isNullOrBlank()) {
            return ExternalLinkValidationResult.Rejected(RejectedReason.HOST_NOT_ALLOWED)
        }
        return ExternalLinkValidationResult.Allowed(uri.toString())
    }

    fun validateBankLink(deepLink: QPayDeepLink): ExternalLinkValidationResult {
        if (deepLink.name !in QPayDeepLink.knownBanks) {
            return ExternalLinkValidationResult.Rejected(RejectedReason.PACKAGE_NOT_ALLOWED)
        }

        val normalized = deepLink.link.trim()
        if (normalized.isBlank()) return ExternalLinkValidationResult.Rejected(RejectedReason.BLANK)
        val uri = parse(normalized) ?: return ExternalLinkValidationResult.Rejected(RejectedReason.INVALID_URI)
        val scheme = uri.scheme?.lowercase(Locale.ROOT)
            ?: return ExternalLinkValidationResult.Rejected(RejectedReason.UNSUPPORTED_SCHEME)
        if (scheme in blockedWebSchemes || scheme !in allowedBankSchemes) {
            return ExternalLinkValidationResult.Rejected(RejectedReason.UNSUPPORTED_SCHEME)
        }
        return ExternalLinkValidationResult.Allowed(uri.toString())
    }

    private fun parse(value: String): URI? {
        return runCatching { URI(value.trim()) }.getOrNull()
    }
}
