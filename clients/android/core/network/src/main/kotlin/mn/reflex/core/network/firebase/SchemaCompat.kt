package mn.reflex.core.network.firebase

import com.google.firebase.Timestamp

internal object SchemaCompat {
    fun string(map: Map<String, Any?>, vararg keys: String): String? {
        return keys.firstNotNullOfOrNull { key ->
            (map[key] as? String)?.trim()?.takeIf { it.isNotEmpty() }
        }
    }

    fun addressString(map: Map<String, Any?>, vararg keys: String): String? {
        return keys.firstNotNullOfOrNull { key ->
            when (val value = map[key]) {
                is String -> value.trim().takeIf { it.isNotEmpty() }
                is Map<*, *> -> {
                    @Suppress("UNCHECKED_CAST")
                    val nested = value as? Map<String, Any?> ?: return@firstNotNullOfOrNull null
                    string(nested, "formatted", "formattedAddress") ?: listOf(
                        string(nested, "city"),
                        string(nested, "district"),
                        string(nested, "khoroo"),
                        string(nested, "building"),
                        string(nested, "apartment")
                    ).filterNotNull().takeIf { it.isNotEmpty() }?.joinToString(", ")
                }
                else -> null
            }
        }
    }

    fun boolean(map: Map<String, Any?>, default: Boolean = false, vararg keys: String): Boolean {
        return keys.firstNotNullOfOrNull { key ->
            when (val value = map[key]) {
                is Boolean -> value
                is String -> value.equals("true", ignoreCase = true)
                is Number -> value.toInt() != 0
                else -> null
            }
        } ?: default
    }

    fun long(map: Map<String, Any?>, vararg keys: String): Long? {
        return keys.firstNotNullOfOrNull { key ->
            when (val value = map[key]) {
                is Long -> value
                is Int -> value.toLong()
                is Double -> value.toLong()
                is Float -> value.toLong()
                is Number -> value.toLong()
                is String -> value.toLongOrNull()
                else -> null
            }
        }
    }

    fun epochMillis(map: Map<String, Any?>, vararg keys: String, fallback: Long = System.currentTimeMillis()): Long {
        return keys.firstNotNullOfOrNull { key ->
            when (val value = map[key]) {
                is Timestamp -> value.toDate().time
                is Long -> value
                is Int -> value.toLong()
                is Double -> value.toLong()
                is Float -> value.toLong()
                is Number -> value.toLong()
                else -> null
            }
        } ?: fallback
    }

    fun epochMillisOrNull(map: Map<String, Any?>, vararg keys: String): Long? {
        return keys.firstNotNullOfOrNull { key ->
            when (val value = map[key]) {
                is Timestamp -> value.toDate().time
                is Long -> value
                is Int -> value.toLong()
                is Double -> value.toLong()
                is Float -> value.toLong()
                is Number -> value.toLong()
                else -> null
            }
        }
    }

    fun stringList(map: Map<String, Any?>, vararg keys: String): List<String> {
        return keys.firstNotNullOfOrNull { key ->
            val raw = map[key] as? List<*> ?: return@firstNotNullOfOrNull null
            raw.mapNotNull { it as? String }
        } ?: emptyList()
    }

    fun mapList(map: Map<String, Any?>, vararg keys: String): List<Map<String, Any?>> {
        return keys.firstNotNullOfOrNull { key ->
            val raw = map[key] as? List<*> ?: return@firstNotNullOfOrNull null
            raw.mapNotNull { item ->
                @Suppress("UNCHECKED_CAST")
                (item as? Map<String, Any?>)
            }
        } ?: emptyList()
    }
}
