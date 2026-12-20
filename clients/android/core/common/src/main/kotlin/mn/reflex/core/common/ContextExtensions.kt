package mn.reflex.core.common

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper

/**
 * The Activity behind this context, or null. Compose sheets and dialogs hand
 * out a ContextThemeWrapper instead of the Activity itself, so a plain
 * `as? Activity` cast is null there (sign-in then silently did nothing).
 */
tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}
