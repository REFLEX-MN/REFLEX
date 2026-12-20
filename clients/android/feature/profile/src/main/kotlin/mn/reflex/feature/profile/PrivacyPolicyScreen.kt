package mn.reflex.feature.profile

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.common.StorefrontInfo
import mn.reflex.core.designsystem.component.ReflexScreenScaffold
import mn.reflex.core.designsystem.component.ReflexScreenTopBar
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme

@Composable
fun PrivacyPolicyScreen(onBack: () -> Unit) {
    ReflexScreenScaffold(
        topBar = {
            ReflexScreenTopBar(
                title = "Нууцлалын бодлого",
                onBack = onBack,
                titleFontSize = 16.sp,
                titleLetterSpacing = 0.sp
            )
        }
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .background(ReflexColors.BackgroundPrimary)
                .verticalScroll(rememberScrollState())
                .padding(ReflexTheme.spacing.screenPadding)
                .padding(bottom = 110.dp)
        ) {
            PrivacySection(
                title = "1. Бидний цуглуулах мэдээлэл",
                content = "REFLEX апп нь захиалга, хүргэлт, хэрэглэгчийн дэмжлэгт хэрэгтэй мэдээллийг ашиглана. Үүнд утасны дугаар, нэр, имэйл, хүргэлтийн хаяг, захиалгын мэдээлэл, дуртай бүтээгдэхүүн, сагсны мэдээлэл, мэдэгдлийн токен, апп ашиглалтын аналитик мэдээлэл орж болно."
            )
            PrivacySection(
                title = "2. Мэдээллийг ашиглах зорилго",
                content = "Бид мэдээллийг нэвтрүүлэх, захиалга үүсгэх, төлбөр шалгах, хүргэлт зохион байгуулах, захиалгын явц мэдэгдэх, хэрэглэгчийн хүсэлтэд хариулах, аппын найдвартай ажиллагааг сайжруулах зорилгоор ашиглана."
            )
            PrivacySection(
                title = "3. Гуравдагч талын үйлчилгээ",
                content = "Төлбөр, баталгаажуулалт, хадгалалт, мэдэгдэл, аналитик, алдааны бүртгэл зэрэг ажиллагаанд QPay, Firebase болон бусад найдвартай үйлчилгээ үзүүлэгч систем ашиглагдаж болно. REFLEX нь хэрэглэгчийн мэдээллийг зар сурталчилгааны tracking зорилгоор худалдахгүй."
            )
            PrivacySection(
                title = "4. Хадгалалт ба устгал",
                content = "Хэрэглэгч профайл хэсгээс бүртгэлээ устгах хүсэлт илгээж болно. Аппд нэвтрэх боломжгүй бол ${StorefrontInfo.PHONE} утас эсвэл Facebook хуудсаар устгалын хүсэлт гаргаж болно. Устгалын дараа профайл, хадгалсан хаяг, мэдэгдэл, сэтгэгдэл устна. Захиалгын бүртгэл үйлчилгээ, татвар, маргаан шийдвэрлэх зорилгоор нэргүй эсвэл хязгаарлагдсан байдлаар хадгалагдаж болно."
            )
            PrivacySection(
                title = "5. Холбоо барих",
                content = "Нууцлалын талаар асуух бол REFLEX-тэй холбогдоно уу.\nУтас: ${StorefrontInfo.PHONE}\nFacebook: ${StorefrontInfo.FACEBOOK_PAGE}\nНийтийн хувилбар: ${StorefrontInfo.PRIVACY_POLICY_URL}\n\nСүүлд шинэчилсэн: 2026.06.02"
            )
        }
    }
}

@Composable
private fun PrivacySection(title: String, content: String) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(bottom = ReflexTheme.spacing.lg)
    ) {
        Text(title, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = ReflexColors.TextPrimary)
        Text(
            content,
            fontSize = 14.sp,
            color = ReflexColors.TextSecondary,
            lineHeight = 20.sp,
            modifier = Modifier.padding(top = ReflexTheme.spacing.sm)
        )
    }
}
