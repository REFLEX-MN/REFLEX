package mn.reflex.feature.auth

import mn.reflex.core.common.findActivity
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import mn.reflex.core.designsystem.component.ReflexScreenScaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.common.Constants
import mn.reflex.core.designsystem.component.ReflexIconAction
import mn.reflex.core.designsystem.component.ReflexLoadingSpinner
import mn.reflex.core.designsystem.component.ReflexWordmark
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.PlayfairDisplay
import mn.reflex.core.designsystem.theme.ReflexTheme

@Composable
fun AuthScreen(
    onBack: () -> Unit,
    onAuthenticated: () -> Unit,
    viewModel: AuthViewModel
) {
    val uiState by viewModel.uiState.collectAsState()
    val activity = LocalContext.current.findActivity()

    LaunchedEffect(uiState.user) {
        if (uiState.user != null) {
            onAuthenticated()
        }
    }

    ReflexScreenScaffold(
        modifier = Modifier.imePadding(),
        backgroundColor = ReflexColors.BackgroundPrimary
    ) { padding ->
        BoxWithConstraints(Modifier.fillMaxSize().padding(padding)) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState())
                    .heightIn(min = maxHeight),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .statusBarsPadding()
                        .height(56.dp)
                        .padding(horizontal = ReflexTheme.spacing.sm)
                ) {
                    if (uiState.codeSent) {
                        ReflexIconAction(
                            imageVector = Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                            contentDescription = "Утасны дугаар руу буцах",
                            tint = ReflexColors.TextPrimary,
                            iconSize = 16.dp,
                            onClick = viewModel::returnToPhoneEntry,
                            modifier = Modifier.align(Alignment.CenterStart)
                        )
                    }
                    ReflexIconAction(
                        imageVector = Icons.Default.Close,
                        contentDescription = "Хаах",
                        tint = ReflexColors.TextPrimary,
                        iconSize = 14.dp,
                        onClick = onBack,
                        modifier = Modifier.align(Alignment.CenterEnd)
                    )
                }

                Spacer(Modifier.weight(1f))

                ReflexWordmark(fontSize = 40.sp)

                Spacer(Modifier.height(ReflexTheme.spacing.xl))

                Box(
                    modifier = Modifier
                        .widthIn(max = 420.dp)
                        .fillMaxWidth()
                        .padding(horizontal = ReflexTheme.spacing.screenPadding)
                ) {
                    Crossfade(
                        targetState = uiState.codeSent,
                        animationSpec = tween(durationMillis = 180),
                        label = "authStepCrossfade"
                    ) { codeSent ->
                        if (!codeSent) {
                            PhoneInputSection(
                                phone = uiState.phone,
                                onPhoneChange = viewModel::updatePhone,
                                isLoading = uiState.isLoading,
                                error = uiState.error,
                                onSendCode = { activity?.let { viewModel.sendOtp(it) } }
                            )
                        } else {
                            OtpInputSection(
                                phone = uiState.phone,
                                otp = uiState.otp,
                                onOtpChange = viewModel::updateOtp,
                                isLoading = uiState.isLoading,
                                error = uiState.error,
                                resendCountdown = uiState.resendCountdown,
                                onResend = { activity?.let { viewModel.sendOtp(it) } },
                                onVerify = viewModel::verifyOtp
                            )
                        }
                    }
                }

                Spacer(Modifier.weight(2f))
            }
        }
    }
}

@Composable
private fun PhoneInputSection(
    phone: String,
    onPhoneChange: (String) -> Unit,
    isLoading: Boolean,
    error: String?,
    onSendCode: () -> Unit
) {
    Column(
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.lg),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.lg),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Text(
                text = "Нэвтрэх",
                fontFamily = PlayfairDisplay,
                fontSize = 28.sp,
                color = ReflexColors.TextPrimary,
                textAlign = TextAlign.Center
            )
            Text(
                text = "Утасны дугаараа оруулна уу",
                fontSize = 14.sp,
                color = ReflexColors.TextSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier.padding(bottom = ReflexTheme.spacing.sm)
            )
        }

        PhoneNumberField(
            phone = phone,
            onPhoneChange = onPhoneChange
        )

        if (error != null) {
            Text(
                text = error,
                color = ReflexColors.TextSecondary,
                fontSize = 12.sp,
                modifier = Modifier.fillMaxWidth()
            )
        }

        AuthPrimaryButton(
            title = "Код илгээх",
            onClick = onSendCode,
            isLoading = isLoading,
            enabled = phone.length == Constants.PHONE_LENGTH,
            modifier = Modifier.padding(top = ReflexTheme.spacing.sm)
        )
    }
}

@Composable
private fun OtpInputSection(
    phone: String,
    otp: String,
    onOtpChange: (String) -> Unit,
    isLoading: Boolean,
    error: String?,
    resendCountdown: Int,
    onResend: () -> Unit,
    onVerify: () -> Unit
) {
    Column(
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.lg),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.lg),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Text(
                text = "Баталгаажуулах код",
                fontFamily = PlayfairDisplay,
                fontSize = 28.sp,
                color = ReflexColors.TextPrimary,
                textAlign = TextAlign.Center
            )
            Text(
                text = "${phone.formattedMongolianPhone()} дугаарт илгээсэн\n6 оронтой кодыг оруулна уу",
                fontSize = 14.sp,
                color = ReflexColors.TextSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier.padding(bottom = ReflexTheme.spacing.sm)
            )
        }

        OtpCodeInput(
            value = otp,
            onValueChange = onOtpChange,
            onComplete = onVerify
        )

        if (error != null) {
            Text(
                text = error,
                color = ReflexColors.TextSecondary,
                fontSize = 12.sp,
                textAlign = TextAlign.Center
            )
        }

        if (resendCountdown > 0) {
            Text(
                text = "Дахин илгээх (${resendCountdown} сек)",
                color = ReflexColors.TextSecondary,
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium
            )
        } else {
            AuthPlainTextAction(onClick = onResend) {
                Text(
                    text = "Дахин илгээх",
                    color = ReflexColors.TextPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium
                )
            }
        }

        AuthPrimaryButton(
            title = "Баталгаажуулах",
            onClick = onVerify,
            isLoading = isLoading,
            enabled = otp.length == Constants.OTP_LENGTH,
            modifier = Modifier.padding(top = ReflexTheme.spacing.sm)
        )
    }
}

@Composable
private fun AuthPlainTextAction(
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    onClick: () -> Unit,
    content: @Composable () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }

    Box(
        modifier = modifier.clickable(
            interactionSource = interactionSource,
            indication = null,
            enabled = enabled,
            onClick = onClick
        ),
        contentAlignment = Alignment.Center
    ) {
        content()
    }
}

@Composable
private fun PhoneNumberField(
    phone: String,
    onPhoneChange: (String) -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(54.dp)
            .clip(androidx.compose.ui.graphics.RectangleShape)
            .border(1.5.dp, ReflexColors.ReflexLightGray, androidx.compose.ui.graphics.RectangleShape)
    ) {
        Box(
            modifier = Modifier
                .background(ReflexColors.ReflexLightGray)
                .height(54.dp)
                .padding(horizontal = ReflexTheme.spacing.md),
            contentAlignment = Alignment.Center
        ) {
            Text(
                text = "+976",
                fontSize = 16.sp,
                fontWeight = FontWeight.Medium,
                color = ReflexColors.TextSecondary
            )
        }

        BasicTextField(
            value = phone,
            onValueChange = { next ->
                onPhoneChange(next.filter { it.isDigit() }.take(Constants.PHONE_LENGTH))
            },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
            singleLine = true,
            textStyle = TextStyle(
                color = ReflexColors.TextPrimary,
                fontSize = 16.sp,
                fontWeight = FontWeight.Medium
            ),
            cursorBrush = SolidColor(ReflexColors.TextPrimary),
            modifier = Modifier
                .weight(1f)
                .height(54.dp)
                .padding(horizontal = ReflexTheme.spacing.md),
            decorationBox = { innerTextField ->
                Box(
                    modifier = Modifier.fillMaxSize(),
                    contentAlignment = Alignment.CenterStart
                ) {
                    if (phone.isEmpty()) {
                        Text(
                            text = "99001122",
                            color = ReflexColors.TextSecondary.copy(alpha = 0.55f),
                            fontSize = 16.sp,
                            fontWeight = FontWeight.Medium
                        )
                    }
                    innerTextField()
                }
            }
        )
    }
}

@Composable
private fun AuthPrimaryButton(
    title: String,
    onClick: () -> Unit,
    isLoading: Boolean,
    enabled: Boolean,
    modifier: Modifier = Modifier
) {
    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()
    val canClick = enabled && !isLoading
    val pressScale by animateFloatAsState(
        targetValue = if (canClick && isPressed) 0.98f else 1f,
        animationSpec = spring(stiffness = 800f, dampingRatio = 0.85f),
        label = "authPrimaryButtonPressScale"
    )
    val backgroundColor = if (enabled) ReflexColors.TextPrimary else ReflexColors.Surface

    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(58.dp)
            .scale(pressScale)
            .clip(androidx.compose.ui.graphics.RectangleShape)
            .background(backgroundColor)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                enabled = canClick,
                onClick = onClick
            ),
        contentAlignment = Alignment.Center
    ) {
        if (isLoading) {
            ReflexLoadingSpinner(
                color = ReflexColors.BackgroundPrimary,
                spinnerSize = 20.dp
            )
        } else {
            Text(
                text = title,
                color = if (enabled) ReflexColors.BackgroundPrimary else ReflexColors.TextSecondary,
                fontSize = 17.sp,
                fontWeight = FontWeight.Normal
            )
        }
    }
}

private fun String.formattedMongolianPhone(): String {
    return if (length == Constants.PHONE_LENGTH) {
        "${take(4)} ${takeLast(4)}"
    } else {
        this
    }
}

@OptIn(ExperimentalComposeUiApi::class)
@Composable
private fun OtpCodeInput(
    value: String,
    onValueChange: (String) -> Unit,
    onComplete: () -> Unit
) {
    val focusRequester = remember { FocusRequester() }
    val keyboardController = LocalSoftwareKeyboardController.current
    val interactionSource = remember { MutableInteractionSource() }

    BasicTextField(
        value = value,
        onValueChange = { next ->
            val filtered = next.filter { it.isDigit() }.take(Constants.OTP_LENGTH)
            onValueChange(filtered)
            if (filtered.length == Constants.OTP_LENGTH && value.length != Constants.OTP_LENGTH) {
                onComplete()
            }
        },
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
        textStyle = TextStyle(color = Color.Transparent),
        cursorBrush = SolidColor(Color.Transparent),
        singleLine = true,
        modifier = Modifier
            .fillMaxWidth()
            .focusRequester(focusRequester)
            .clickable(
                interactionSource = interactionSource,
                indication = null
            ) {
                focusRequester.requestFocus()
                keyboardController?.show()
            },
        decorationBox = { innerTextField ->
            Box(
                modifier = Modifier.fillMaxWidth(),
                contentAlignment = Alignment.Center
            ) {
                Row(
                    modifier = Modifier.widthIn(max = 328.dp).fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally)
                ) {
                    repeat(Constants.OTP_LENGTH) { index ->
                        val digit = value.getOrNull(index)?.toString()
                        val isCurrentIndex = value.length == index
                        val isFilled = digit != null
                        val borderColor = when {
                            isCurrentIndex -> ReflexColors.TextPrimary
                            isFilled -> ReflexColors.ReflexBlack
                            else -> ReflexColors.ReflexLightGray
                        }
                        val animatedBorderColor by animateColorAsState(
                            targetValue = borderColor,
                            animationSpec = spring(stiffness = 700f, dampingRatio = 0.8f),
                            label = "otpDigitBorderColor"
                        )
                        val animatedBorderWidth by animateDpAsState(
                            targetValue = if (isCurrentIndex) 2.dp else 1.5.dp,
                            animationSpec = spring(stiffness = 700f, dampingRatio = 0.8f),
                            label = "otpDigitBorderWidth"
                        )
                        val digitAlpha by animateFloatAsState(
                            targetValue = if (isFilled) 1f else 0f,
                            animationSpec = spring(stiffness = 700f, dampingRatio = 0.8f),
                            label = "otpDigitAlpha"
                        )
                        val digitScale by animateFloatAsState(
                            targetValue = if (isFilled) 1f else 0.92f,
                            animationSpec = spring(stiffness = 700f, dampingRatio = 0.8f),
                            label = "otpDigitScale"
                        )
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .height(56.dp)
                                .background(ReflexColors.BackgroundPrimary, androidx.compose.ui.graphics.RectangleShape)
                                .border(
                                    width = animatedBorderWidth,
                                    color = animatedBorderColor,
                                    shape = androidx.compose.ui.graphics.RectangleShape
                                ),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = digit.orEmpty(),
                                fontSize = 24.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = ReflexColors.TextPrimary.copy(alpha = digitAlpha),
                                modifier = Modifier.scale(digitScale)
                            )
                        }
                    }
                }
                Box(modifier = Modifier.size(1.dp)) {
                    innerTextField()
                }
            }
        }
    )

    LaunchedEffect(Unit) {
        focusRequester.requestFocus()
        keyboardController?.show()
    }
}
