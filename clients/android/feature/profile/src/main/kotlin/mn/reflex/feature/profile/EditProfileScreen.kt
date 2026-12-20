package mn.reflex.feature.profile

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Email
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Phone
import androidx.compose.material3.Icon
import mn.reflex.core.designsystem.component.ReflexScreenScaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.component.LoadingIndicator
import mn.reflex.core.designsystem.component.ReflexLoadingSpinner
import mn.reflex.core.designsystem.component.ReflexScreenTopBar
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme

@Composable
fun EditProfileScreen(
    viewModel: EditProfileViewModel,
    onBack: () -> Unit
) {
    val uiState by viewModel.uiState.collectAsState()
    val user = uiState.user
    val isValid = uiState.fullName.trim().isNotEmpty()
    val hasChanges = uiState.fullName != user?.fullName.orEmpty() ||
        uiState.email != user?.email.orEmpty()

    LaunchedEffect(uiState.isSaved) {
        if (uiState.isSaved) {
            onBack()
        }
    }

    ReflexScreenScaffold(
        topBar = {
            ReflexScreenTopBar(
                title = "Профайл засах",
                titleFontSize = 16.sp,
                titleLetterSpacing = 0.sp,
                startContent = {
                    ProfileToolbarAction(onClick = onBack) {
                        Text("Болих", color = ReflexColors.TextSecondary)
                    }
                },
                endContent = {
                    ProfileToolbarAction(
                        onClick = viewModel::save,
                        enabled = isValid && hasChanges && !uiState.isSaving
                    ) {
                        if (uiState.isSaving) {
                            ReflexLoadingSpinner(
                                color = ReflexColors.TextPrimary,
                                spinnerSize = 18.dp
                            )
                        } else {
                            Text(
                                "Хадгалах",
                                color = if (isValid && hasChanges) ReflexColors.TextPrimary else ReflexColors.TextSecondary
                            )
                        }
                    }
                }
            )
        }
    ) { padding ->
        if (uiState.isLoading) {
            LoadingIndicator()
            return@ReflexScreenScaffold
        }

        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .background(ReflexColors.BackgroundPrimary)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = ReflexTheme.spacing.screenPadding)
                .padding(top = ReflexTheme.spacing.lg)
                .padding(bottom = 110.dp)
        ) {
            val initials = uiState.fullName.take(1).uppercase()

            Box(
                modifier = Modifier
                    .size(100.dp)
                    .clip(CircleShape)
                    .background(ReflexColors.BackgroundSecondary)
                    .align(Alignment.CenterHorizontally),
                contentAlignment = Alignment.Center
            ) {
                Text(initials, fontSize = 36.sp, fontWeight = FontWeight.Normal, color = ReflexColors.TextPrimary)
            }

            Spacer(Modifier.height(ReflexTheme.spacing.lg))

            ProfileFieldLabel("НЭР")
            ProfileInputCard(
                value = uiState.fullName,
                onValueChange = viewModel::updateFullName,
                placeholder = "Овог, нэр",
                icon = Icons.Default.Person
            )

            Spacer(Modifier.height(ReflexTheme.spacing.md))

            ProfileFieldLabel("УТАС")
            ProfileReadOnlyCard(
                value = user?.phone?.takeIf { it.isNotBlank() } ?: "-",
                icon = Icons.Default.Phone
            )

            Spacer(Modifier.height(ReflexTheme.spacing.md))

            ProfileFieldLabel("ИМЭЙЛ")
            ProfileInputCard(
                value = uiState.email,
                onValueChange = viewModel::updateEmail,
                placeholder = "Имэйл хаяг",
                icon = Icons.Default.Email,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email)
            )

            if (uiState.error != null) {
                Spacer(Modifier.height(ReflexTheme.spacing.sm))
                Text(uiState.error!!, color = ReflexColors.TextSecondary, fontSize = 14.sp)
            }

            Spacer(Modifier.height(ReflexTheme.spacing.lg))
        }
    }
}

@Composable
private fun ProfileToolbarAction(
    enabled: Boolean = true,
    onClick: () -> Unit,
    content: @Composable () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }

    Box(
        modifier = Modifier
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                enabled = enabled,
                onClick = onClick
            )
            .padding(horizontal = ReflexTheme.spacing.sm, vertical = ReflexTheme.spacing.xs),
        contentAlignment = Alignment.Center
    ) {
        content()
    }
}

@Composable
private fun ProfileFieldLabel(text: String) {
    Text(
        text,
        fontSize = 12.sp,
        fontWeight = FontWeight.Medium,
        letterSpacing = 1.sp,
        color = ReflexColors.TextSecondary,
        modifier = Modifier.padding(bottom = ReflexTheme.spacing.xs)
    )
}

@Composable
private fun ProfileInputCard(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    icon: ImageVector,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .background(ReflexColors.BackgroundSecondary)
            .padding(horizontal = ReflexTheme.spacing.md, vertical = ReflexTheme.spacing.md),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(modifier = Modifier.width(24.dp), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = ReflexColors.TextSecondary, modifier = Modifier.size(16.dp))
        }
        Spacer(Modifier.width(ReflexTheme.spacing.sm))
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            modifier = Modifier.weight(1f),
            singleLine = true,
            textStyle = androidx.compose.ui.text.TextStyle(
                color = ReflexColors.TextPrimary,
                fontSize = 15.sp
            ),
            keyboardOptions = keyboardOptions,
            cursorBrush = SolidColor(ReflexColors.TextPrimary),
            decorationBox = { innerTextField ->
                Box {
                    if (value.isBlank()) {
                        Text(placeholder, color = ReflexColors.TextSecondary, fontSize = 15.sp)
                    }
                    innerTextField()
                }
            }
        )
    }
}

@Composable
private fun ProfileReadOnlyCard(value: String, icon: ImageVector) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .background(ReflexColors.BackgroundSecondary)
            .padding(horizontal = ReflexTheme.spacing.md, vertical = ReflexTheme.spacing.md),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(modifier = Modifier.width(24.dp), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = ReflexColors.TextSecondary, modifier = Modifier.size(16.dp))
        }
        Spacer(Modifier.width(ReflexTheme.spacing.sm))
        Text(value, fontSize = 15.sp, color = ReflexColors.TextPrimary)
    }
}
