package mn.reflex.feature.profile

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import mn.reflex.core.designsystem.component.ReflexScreenScaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.common.StorefrontInfo
import mn.reflex.core.designsystem.component.ReflexScreenTopBar
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme

@Composable
fun TermsScreen(onBack: () -> Unit, onPrivacy: () -> Unit = {}) {
    ReflexScreenScaffold(
        topBar = {
            ReflexScreenTopBar(
                title = "Үйлчилгээний нөхцөл",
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
            Text("Нууцлалын бодлого", color = ReflexColors.TextPrimary,
                modifier = Modifier.fillMaxWidth().padding(bottom = 24.dp).then(Modifier.clickable(onClick = onPrivacy)))
            TermsSection(
                title = "1. Ерөнхий зүйл",
                content = "REFLEX аппликейшныг ашигласнаар та энэхүү нөхцөлийг бүрэн хүлээн зөвшөөрч байна. Бид нөхцөлд өөрчлөлт оруулах эрхтэй бөгөөд өөрчлөлт орсон тохиолдолд аппликейшнээр мэдэгдэнэ.\n\nСүүлд шинэчилсэн: 2025.01.01"
            )
            TermsSection(
                title = "2. Бүтээгдэхүүн",
                content = "Бүтээгдэхүүний зураг нь лавлах зориулалттай. Дэлгэцний тохиргооноос хамааран өнгө бага зэрэг ялгаатай харагдаж болно. Размер нь стандарт хэмжээсээр тодорхойлогдоно. Бүтээгдэхүүний нөөц хязгаарлагдмал."
            )
            TermsSection(
                title = "3. Үнэ, төлбөр",
                content = "Бүх үнэ Монгол төгрөгөөр илэрхийлэгдэнэ. Үнэ урьдчилан мэдэгдэлгүй өөрчлөгдөж болно. Төлбөр зөвхөн QPay-ээр хийгдэнэ. Бид таны картын мэдээллийг хадгалдаггүй. Захиалга төлбөр амжилттай төлөгдсөний дараа баталгаажна."
            )
            TermsSection(
                title = "4. Захиалга",
                content = "Захиалга баталгаажсан тухай мэдэгдэл аппликейшнээр илгээгдэнэ. Бүтээгдэхүүн дууссан тохиолдолд захиалгыг цуцлах эрхтэй. Төлбөр төлөгдсөний дараа захиалга цуцлагдахгүй."
            )
            TermsSection(
                title = "5. Хүргэлт",
                content = "Улаанбаатар хотод 1-3 ажлын өдөрт хүргэнэ. Хүргэлтийн төлбөр 6,000₮. Дэлгүүрээс авах үнэгүй. Давагдашгүй хүчин зүйлээс үүдсэн саатлын хариуцлага хүлээхгүй."
            )
            TermsSection(
                title = "6. Оюуны өмч",
                content = "REFLEX-ийн лого, брэнд, зураг зэрэг бүх контент хамгаалагдсан. Хэрэглэгч зөвшөөрөлгүй хуулбарлах, түгээхийг хориглоно."
            )
            TermsSection(
                title = "7. Хариуцлага",
                content = "Аппликейшн \"байгаа байдлаар\" нийлүүлэгдэнэ. Шууд бус хохирлын хариуцлага хүлээхгүй. Хариуцлагын дээд хэмжээ захиалгын үнээр хязгаарлагдана. Гуравдагч талын үйлчилгээний (QPay, хүргэлт) хариуцлага хүлээхгүй."
            )
            TermsSection(
                title = "8. Нууцлал",
                content = "Утасны дугаар зөвхөн нэвтрэхэд ашиглагдана. Хаяг зөвхөн хүргэлтэд ашиглагдана. Төлбөр QPay-ээр аюулгүй боловсруулагдана. Аппын сайжруулалтад аналитик ашиглана. Таны мэдээллийг гуравдагч талд худалдахгүй."
            )
            TermsSection(
                title = "9. Холбоо барих",
                content = "Facebook: ${StorefrontInfo.FACEBOOK_PAGE}\nУтас: ${StorefrontInfo.PHONE}\nХаяг: ${StorefrontInfo.ADDRESS}\nGoogle Maps: ${StorefrontInfo.GOOGLE_MAPS_SHARE_URL}"
            )
        }
    }
}

@Composable
private fun TermsSection(title: String, content: String) {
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
