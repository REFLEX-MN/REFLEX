package mn.reflex.core.domain.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ExternalLinkPolicyTest {

    @Test
    fun `campaign links allow backend web links like iOS`() {
        val reflexLink = ExternalLinkPolicy.validateCampaignLink("https://reflex.example/sale")
        val externalLink = ExternalLinkPolicy.validateCampaignLink("https://instagram.com/reflex.example")
        val rejected = ExternalLinkPolicy.validateCampaignLink("intent://evil")

        assertTrue(reflexLink is ExternalLinkValidationResult.Allowed)
        assertTrue(externalLink is ExternalLinkValidationResult.Allowed)
        assertEquals(
            RejectedReason.UNSUPPORTED_SCHEME,
            (rejected as ExternalLinkValidationResult.Rejected).reason
        )
    }

    @Test
    fun `bank links require explicit allowed scheme`() {
        val allowed = ExternalLinkPolicy.validateBankLink(
            QPayDeepLink(name = "Khan bank", link = "khanbank://qpay/pay?id=1")
        )
        val rejected = ExternalLinkPolicy.validateBankLink(
            QPayDeepLink(name = "Khan bank", link = "intent://qpay/pay?id=1")
        )

        assertTrue(allowed is ExternalLinkValidationResult.Allowed)
        assertEquals(
            RejectedReason.UNSUPPORTED_SCHEME,
            (rejected as ExternalLinkValidationResult.Rejected).reason
        )
    }

    @Test
    fun `bank links allow the shipped iOS QPay bank names and schemes`() {
        val links = listOf(
            QPayDeepLink(name = "Golomt bank", link = "golomtbank://qpay/pay?id=1"),
            QPayDeepLink(name = "Trade and Development bank", link = "tdbmbank://qpay/pay?id=1"),
            QPayDeepLink(name = "State bank 3.0", link = "statebank://qpay/pay?id=1"),
            QPayDeepLink(name = "Xac bank", link = "xacbank://qpay/pay?id=1"),
            QPayDeepLink(name = "Most money", link = "mostmoney://qpay/pay?id=1"),
            QPayDeepLink(name = "Pocket", link = "pocket://qpay/pay?id=1"),
            QPayDeepLink(name = "qPay wallet", link = "qpay://qpay/pay?id=1"),
            QPayDeepLink(name = "National investment bank", link = "nibank://qpay/pay?id=1"),
            QPayDeepLink(name = "Toki App", link = "toki://qpay/pay?id=1"),
            QPayDeepLink(name = "Arig bank", link = "arigbank://qpay/pay?id=1"),
            QPayDeepLink(name = "Happy Pay", link = "happypay://qpay/pay?id=1")
        )

        links.forEach { link ->
            assertTrue(
                "${link.name} should be allowed",
                ExternalLinkPolicy.validateBankLink(link) is ExternalLinkValidationResult.Allowed
            )
        }
    }
}
