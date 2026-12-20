package mn.reflex

import android.os.Bundle
import androidx.test.platform.app.InstrumentationRegistry

internal fun reportQaEvidence(message: String) {
    InstrumentationRegistry.getInstrumentation().sendStatus(2, Bundle().apply {
        putString("stream", "$message\n")
    })
}
