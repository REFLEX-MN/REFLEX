package mn.reflex.core.domain.model

import kotlinx.serialization.Serializable
import java.time.LocalDate
import java.time.format.DateTimeFormatter

@Serializable
data class ProductPreorder(val etaMinDays: Int, val etaMaxDays: Int) {
    val etaText get() = if (etaMinDays == etaMaxDays) "$etaMinDays хоног" else "$etaMinDays-$etaMaxDays хоног"
    val arrivalDeadlineText get() = dateAfter(etaMaxDays)
    val arrivalWindowText get() = if (etaMinDays == etaMaxDays) arrivalDeadlineText else "${dateAfter(etaMinDays)} – $arrivalDeadlineText"
    private fun dateAfter(days: Int) = LocalDate.now().plusDays(days.toLong()).format(DateTimeFormatter.ofPattern("MM.dd"))
}
