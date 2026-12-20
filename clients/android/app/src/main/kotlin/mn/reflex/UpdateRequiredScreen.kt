package mn.reflex

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.component.ReflexWordmark
import mn.reflex.core.designsystem.theme.ReflexColors

/**
 * Full-screen blocking gate shown when the installed version is below the
 * Remote Config minimum and forceUpdate is enabled. No dismissal on purpose.
 */
@Composable
fun UpdateRequiredScreen() {
    val context = LocalContext.current

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(ReflexColors.ReflexWhite)
            .padding(horizontal = 32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        ReflexWordmark(fontSize = 40.sp)
        Spacer(modifier = Modifier.height(32.dp))
        Text(
            text = "Шинэ хувилбар гарсан байна",
            fontSize = 20.sp,
            fontWeight = FontWeight.SemiBold,
            color = ReflexColors.ReflexBlack,
            textAlign = TextAlign.Center
        )
        Spacer(modifier = Modifier.height(12.dp))
        Text(
            text = "Аппын энэ хувилбар хуучирсан тул үргэлжлүүлэн ашиглахын тулд шинэчлэнэ үү.",
            fontSize = 15.sp,
            color = ReflexColors.ReflexBlack.copy(alpha = 0.7f),
            textAlign = TextAlign.Center
        )
        Spacer(modifier = Modifier.height(32.dp))
        Button(
            onClick = { openPlayStore(context) },
            modifier = Modifier
                .fillMaxWidth()
                .height(52.dp),
            shape = RoundedCornerShape(12.dp),
            colors = ButtonDefaults.buttonColors(
                containerColor = ReflexColors.TextPrimary,
                contentColor = ReflexColors.BackgroundPrimary
            )
        ) {
            Text(
                text = "Шинэчлэх",
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold
            )
        }
    }
}

private fun openPlayStore(context: Context) {
    // Debug builds append ".debug"; the store listing is the release id.
    val packageName = context.packageName.removeSuffix(".debug")
    try {
        context.startActivity(
            Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$packageName"))
        )
    } catch (error: ActivityNotFoundException) {
        context.startActivity(
            Intent(
                Intent.ACTION_VIEW,
                Uri.parse("https://play.google.com/store/apps/details?id=$packageName")
            )
        )
    }
}
