package mn.reflex.core.designsystem.component

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.theme.ReflexColors

/** Leading screen title and optional count, matching the iOS in-content header. */
@Composable
fun ScreenHeader(title: String, note: String? = null, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth().background(ReflexColors.BackgroundPrimary)
        .padding(start = 17.dp, end = 17.dp, top = 23.dp, bottom = 14.dp)) {
        Text(title, fontSize = 20.sp, fontWeight = FontWeight.Bold, fontFamily = mn.reflex.core.designsystem.theme.ReflexDisplay, color = ReflexColors.TextPrimary,
            modifier = Modifier.weight(1f).alignByBaseline().semantics { heading() })
        if (note != null) Text(note, fontSize = 13.5.sp, color = ReflexColors.TextSecondary,
            modifier = Modifier.alignByBaseline())
    }
}
