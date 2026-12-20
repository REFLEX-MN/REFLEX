package mn.reflex.core.designsystem.component

import androidx.compose.foundation.border
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme

@Composable
fun ReflexSearchBar(
    query: String,
    onQueryChange: (String) -> Unit,
    placeholder: String = "Бараа, брэнд хайх…",
    onClear: () -> Unit = { onQueryChange("") },
    searchHistory: List<String> = emptyList(),
    onSearchSubmit: ((String) -> Unit)? = null,
    onHistorySelect: ((String) -> Unit)? = null,
    onHistoryRemove: ((String) -> Unit)? = null,
    onHistoryClear: (() -> Unit)? = null,
    modifier: Modifier = Modifier
) {
    var isFocused by remember { mutableStateOf(false) }
    val focusManager = LocalFocusManager.current
    val clearInteractionSource = remember { MutableInteractionSource() }
    val cancelInteractionSource = remember { MutableInteractionSource() }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.md)
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(
                modifier = Modifier
                    .weight(1f)
                    .border(1.dp, ReflexColors.Hairline)
                    .background(ReflexColors.BackgroundPrimary)
                    .padding(horizontal = 15.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(
                    imageVector = Icons.Default.Search,
                    contentDescription = null,
                    tint = ReflexColors.ReflexGray,
                    modifier = Modifier.size(16.dp)
                )

                Box(
                    modifier = Modifier
                        .weight(1f)
                        .padding(horizontal = ReflexTheme.spacing.sm),
                    contentAlignment = Alignment.CenterStart
                ) {
                    if (query.isEmpty()) {
                        Text(
                            text = placeholder,
                            style = TextStyle(
                                fontSize = 15.sp,
                                fontWeight = FontWeight.Normal,
                                color = ReflexColors.ReflexGray
                            )
                        )
                    }

                    BasicTextField(
                        value = query,
                        onValueChange = onQueryChange,
                        singleLine = true,
                        textStyle = TextStyle(
                            fontSize = 15.sp,
                            fontWeight = FontWeight.Normal,
                            color = ReflexColors.TextPrimary
                        ),
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                        keyboardActions = KeyboardActions(
                            onSearch = {
                                if (query.isNotBlank()) {
                                    onSearchSubmit?.invoke(query)
                                }
                            }
                        ),
                        cursorBrush = SolidColor(ReflexColors.TextPrimary),
                        modifier = Modifier
                            .fillMaxWidth()
                            .onFocusChanged { isFocused = it.isFocused }
                    )
                }

                if (query.isNotEmpty()) {
                    Box(
                        modifier = Modifier
                            .size(22.dp)
                            .clickable(
                                interactionSource = clearInteractionSource,
                                indication = null,
                                onClick = onClear
                            ),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Default.Cancel,
                            contentDescription = "Хайлтын түүхийг арилгах",
                            tint = ReflexColors.TextSecondary,
                            modifier = Modifier.size(16.dp)
                        )
                    }
                }
            }

            if (isFocused) {
                Text(
                    text = "Болих",
                    color = ReflexColors.TextPrimary,
                    style = TextStyle(fontSize = 14.sp),
                    modifier = Modifier.clickable(
                        interactionSource = cancelInteractionSource,
                        indication = null
                    ) {
                        onClear()
                        focusManager.clearFocus()
                        isFocused = false
                    }
                )
            }
        }

        if (isFocused && query.isEmpty() && searchHistory.isNotEmpty()) {
            SearchHistoryPanel(
                searchHistory = searchHistory,
                onHistorySelect = { selected ->
                    onQueryChange(selected)
                    onHistorySelect?.invoke(selected)
                    focusManager.clearFocus()
                    isFocused = false
                },
                onHistoryRemove = onHistoryRemove,
                onHistoryClear = onHistoryClear
            )
        }
    }
}

@Composable
private fun SearchHistoryPanel(
    searchHistory: List<String>,
    onHistorySelect: (String) -> Unit,
    onHistoryRemove: ((String) -> Unit)?,
    onHistoryClear: (() -> Unit)?
) {
    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = "Сүүлд хайсан",
                color = ReflexColors.TextPrimary,
                style = TextStyle(fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
            )
            Spacer(Modifier.weight(1f))
            if (onHistoryClear != null && searchHistory.isNotEmpty()) {
                val historyClearInteractionSource = remember { MutableInteractionSource() }
                Text(
                    text = "Цэвэрлэх",
                    color = ReflexColors.TextSecondary,
                    style = TextStyle(fontSize = 13.sp),
                    modifier = Modifier.clickable(
                        interactionSource = historyClearInteractionSource,
                        indication = null,
                        onClick = onHistoryClear
                    )
                )
            }
        }

        @OptIn(ExperimentalLayoutApi::class)
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs),
            verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs)
        ) {
            searchHistory.forEach { query ->
                SearchHistoryChip(
                    query = query,
                    onTap = { onHistorySelect(query) },
                    onRemove = onHistoryRemove?.let { { it(query) } }
                )
            }
        }
    }
}

@Composable
private fun SearchHistoryChip(
    query: String,
    onTap: () -> Unit,
    onRemove: (() -> Unit)?
) {
    val tapInteractionSource = remember { MutableInteractionSource() }
    val removeInteractionSource = remember { MutableInteractionSource() }

    Row(
        modifier = Modifier
            .clip(RoundedCornerShape(100.dp))
            .background(ReflexColors.BackgroundSecondary)
            .padding(horizontal = ReflexTheme.spacing.sm, vertical = ReflexTheme.spacing.xs),
        horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Row(
            modifier = Modifier.clickable(
                interactionSource = tapInteractionSource,
                indication = null,
                onClick = onTap
            ),
            horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                imageVector = Icons.Default.History,
                contentDescription = null,
                tint = ReflexColors.TextSecondary,
                modifier = Modifier.size(12.dp)
            )
            Text(
                text = query,
                color = ReflexColors.TextPrimary,
                style = TextStyle(fontSize = 14.sp)
            )
        }

        if (onRemove != null) {
            Icon(
                imageVector = Icons.Default.Close,
                contentDescription = null,
                tint = ReflexColors.TextSecondary,
                modifier = Modifier
                    .size(10.dp)
                    .clickable(
                        interactionSource = removeInteractionSource,
                        indication = null,
                        onClick = onRemove
                    )
            )
        }
    }
}
