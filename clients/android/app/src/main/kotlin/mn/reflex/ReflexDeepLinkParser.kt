package mn.reflex

import java.net.URI
import java.util.Locale

internal object ReflexDeepLinkParser {
    private const val OrdersTarget = "orders"
    private const val SaleCategoryId = "sale"
    private const val NewArrivalsCategoryId = "new-arrivals"
    private val reflexHosts = setOf("shop.example.invalid")

    fun isHome(rawUrl: String?): Boolean {
        val uri = parse(rawUrl) ?: return false
        if (uri.userInfo != null || (uri.port != -1 && uri.port != 443)) return false
        return when (uri.scheme) {
            "reflex" -> uri.port == -1 && uri.linkHost() == "home" && uri.pathSegments().isEmpty()
            "https" -> uri.linkHost() in reflexHosts && uri.pathSegments() == listOf("home")
            else -> false
        }
    }

    fun productId(
        rawUrl: String?,
        notificationType: String? = null,
        productId: String? = null
    ): String? {
        if (isExplicitScreenLink(rawUrl)) return null
        if (notificationType == "new_arrival") {
            productId?.trim()?.takeIf { it.isNotBlank() }?.let { return it }
        }

        val uri = parse(rawUrl) ?: return null
        val host = uri.linkHost()
        return when {
            uri.scheme == "https" && host in reflexHosts -> {
                val parts = uri.pathSegments()
                if (parts.size >= 2 && parts[0].equals("product", ignoreCase = true)) parts[1] else null
            }
            uri.scheme == "reflex" && host == "product" -> uri.pathSegments().firstOrNull()
            else -> null
        }
    }

    fun categoryId(
        rawUrl: String?,
        notificationType: String? = null,
        categoryId: String? = null
    ): String? {
        if (isExplicitScreenLink(rawUrl)) return null
        if (rawUrl != null && notificationType != null) {
            categoryId(rawUrl)?.let { return it }
        }
        if (notificationType == "promotion") {
            return categoryId?.trim()?.takeIf { it.isNotBlank() } ?: SaleCategoryId
        }
        if (notificationType == "new_arrival") {
            return categoryId?.trim()?.takeIf { it.isNotBlank() } ?: NewArrivalsCategoryId
        }

        val uri = parse(rawUrl) ?: return null
        val host = uri.linkHost()
        return when {
            uri.scheme == "https" && host in reflexHosts -> {
                val parts = uri.pathSegments()
                val first = parts.firstOrNull()?.lowercase(Locale.ROOT)
                when {
                    parts.size >= 2 && first == "category" -> parts[1]
                    parts.size == 1 && (first == "sale" || first == "promotion") -> SaleCategoryId
                    parts.size == 1 && first == "new-arrivals" -> NewArrivalsCategoryId
                    else -> null
                }
            }
            uri.scheme == "reflex" && host == "category" -> uri.pathSegments().firstOrNull()
            uri.scheme == "reflex" && (host == "sale" || host == "promotion") -> SaleCategoryId
            uri.scheme == "reflex" && host in setOf("new-arrivals", "new_arrivals", "newarrivals") ->
                NewArrivalsCategoryId
            else -> null
        }
    }

    /**
     * Home section id from `reflex://collection/<id>` or
     * `https://shop.example.invalid/collection/<id>`, like iOS
     * CustomerDeepLink.collection. Collection links carry no notification
     * type fallback: only an explicit link opens one.
     */
    fun collectionId(rawUrl: String?): String? {
        val uri = parse(rawUrl) ?: return null
        if (uri.userInfo != null) return null
        val route = when (uri.scheme?.lowercase(Locale.ROOT)) {
            "reflex" -> if (uri.port == -1) listOfNotNull(uri.linkHost()) + uri.pathSegments() else return null
            "https" -> if (uri.linkHost() in reflexHosts && (uri.port == -1 || uri.port == 443)) uri.pathSegments() else return null
            else -> return null
        }
        if (route.size != 2 || !route[0].equals("collection", ignoreCase = true)) return null
        return route[1].takeIf { id -> id != "." && id != ".." && id.none { it.isWhitespace() || it == '\\' } }
    }

    fun orderTarget(
        rawUrl: String?,
        notificationType: String? = null,
        orderId: String? = null
    ): String? {
        if (isExplicitScreenLink(rawUrl)) return null
        if (notificationType == "order_update") {
            return orderId?.takeIf { it.isNotBlank() } ?: OrdersTarget
        }

        val uri = parse(rawUrl) ?: return null
        val host = uri.linkHost()
        return when {
            uri.scheme == "https" && host in reflexHosts -> {
                val parts = uri.pathSegments()
                when {
                    parts.isNotEmpty() && parts[0].equals("order", ignoreCase = true) ->
                        parts.getOrNull(1) ?: OrdersTarget
                    parts.isNotEmpty() && parts[0].equals("orders", ignoreCase = true) ->
                        parts.getOrNull(1) ?: OrdersTarget
                    else -> null
                }
            }
            uri.scheme == "reflex" && (host == "order" || host == "orders") ->
                uri.pathSegments().firstOrNull() ?: OrdersTarget
            else -> null
        }
    }

    // Home and collection links name their own screen, so they beat the
    // broad notification-type fallbacks (promotion -> sale, and so on).
    private fun isExplicitScreenLink(rawUrl: String?): Boolean =
        isHome(rawUrl) || collectionId(rawUrl) != null

    private fun parse(rawUrl: String?): URI? {
        val normalized = rawUrl?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        return runCatching { URI(normalized) }.getOrNull()
    }

    private fun URI.linkHost(): String? =
        (host ?: takeIf { scheme == "reflex" }?.rawAuthority)
            ?.lowercase(Locale.ROOT)

    private fun URI.pathSegments(): List<String> =
        path.orEmpty()
            .split("/")
            .filter { it.isNotBlank() }
}
