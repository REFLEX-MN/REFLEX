package mn.reflex.feature.checkout

import mn.reflex.core.common.findActivity
import android.graphics.BitmapFactory
import android.util.Base64
import android.view.WindowManager
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccessTime
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import mn.reflex.core.designsystem.component.ReflexScreenScaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import kotlinx.coroutines.delay
import mn.reflex.core.designsystem.component.CachedImage
import mn.reflex.core.designsystem.component.ReflexAlertDialog
import mn.reflex.core.designsystem.component.ReflexIconAction
import mn.reflex.core.designsystem.component.ReflexLoadingSpinner
import mn.reflex.core.designsystem.component.ReflexScreenTopBar
import mn.reflex.core.designsystem.theme.PlayfairDisplay
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme
import mn.reflex.core.domain.model.QPayDeepLink
import mn.reflex.core.domain.model.formatAsMoney

@Composable
fun QPayPaymentScreen(
    viewModel: QPayPaymentViewModel,
    onPaymentSuccess: (CheckoutCompletionResult) -> Unit,
    onCancel: () -> Unit
) {
    val uiState by viewModel.uiState.collectAsState()
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val bankAppPrompt = uiState.bankAppPrompt
    var appeared by remember { mutableStateOf(false) }
    val contentAlpha by animateFloatAsState(
        targetValue = if (appeared) 1f else 0f,
        animationSpec = spring(),
        label = "qpayContentAlpha"
    )
    val contentOffset by animateFloatAsState(
        targetValue = if (appeared) 0f else 20f,
        animationSpec = spring(),
        label = "qpayContentOffset"
    )

    if (uiState.statusUnknown && !uiState.isPolling) {
        ReflexAlertDialog(
            title = "Төлбөр",
            message = "Төлбөрийн төлөв тодорхойгүй байна.",
            confirmText = "Дахин шалгах",
            onConfirm = viewModel::retryStatusCheck,
            dismissText = "Буцах",
            onDismissAction = onCancel,
            onDismissRequest = onCancel
        )
    } else if (bankAppPrompt != null) {
        ReflexAlertDialog(
            onDismissRequest = viewModel::consumeBankAppPrompt,
            title = "${bankAppPrompt.name} апп",
            message = "${bankAppPrompt.name} апп суугдаагүй байна. Төлбөр хийхийн тулд уг банкны аппыг татаж суулгана уу.",
            confirmText = "Play Store-оос татах",
            onConfirm = {
                viewModel.openPlayStoreForBank(context, bankAppPrompt)
                viewModel.consumeBankAppPrompt()
            },
            dismissText = "Болих",
            onDismissAction = viewModel::consumeBankAppPrompt
        )
    }

    LaunchedEffect(uiState.completionResult) {
        uiState.completionResult?.let { result ->
            kotlinx.coroutines.delay(300)
            onPaymentSuccess(result)
            viewModel.consumeCompletionResult()
        }
    }

    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                viewModel.onAppResumed()
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    DisposableEffect(context) {
        val activity = context.findActivity()
        activity?.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        onDispose {
            activity?.window?.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    LaunchedEffect(Unit) {
        viewModel.trackScreen()
        delay(100)
        appeared = true
    }

    ReflexScreenScaffold(
        topBar = {
            ReflexScreenTopBar(
                title = "ТӨЛБӨР",
                endContent = {
                    ReflexIconAction(
                        imageVector = Icons.Default.Close,
                        contentDescription = "Хаах",
                        tint = ReflexColors.TextSecondary,
                        iconSize = 14.dp,
                        onClick = { viewModel.cancel(onCancel) }
                    )
                }
            )
        }
    ) { padding ->
        val showsPaymentSuccess = uiState.completionResult != null ||
            (uiState.isPaid && uiState.error == null)
        val showsPinnedCancel = uiState.completionResult == null &&
            !uiState.isFinalizingOrder &&
            !uiState.isPaid &&
            !uiState.isClosed &&
            !uiState.statusUnknown &&
            uiState.error == null

        Box(
            modifier = Modifier
                .testTag("qpay-payment-screen")
                .fillMaxSize()
                .wrapContentWidth(Alignment.CenterHorizontally)
                .widthIn(max = 640.dp)
                .padding(padding)
                .background(ReflexColors.BackgroundPrimary)
        ) {
            if (showsPaymentSuccess) {
                Box(
                    modifier = Modifier.fillMaxSize(),
                    contentAlignment = Alignment.Center
                ) {
                    QPaySuccessState()
                }
            } else {
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = ReflexTheme.spacing.screenPadding)
                        .padding(top = ReflexTheme.spacing.lg, bottom = ReflexTheme.spacing.md)
                        .padding(bottom = if (showsPinnedCancel) 74.dp else 0.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                            QPayAmountCard(
                                amount = uiState.amount.formatAsMoney(),
                                remainingSeconds = uiState.remainingSeconds,
                                modifier = Modifier
                                    .alpha(contentAlpha)
                                    .offset(y = contentOffset.dp)
                            )

                            Spacer(Modifier.height(ReflexTheme.spacing.lg))

                    when {
                        uiState.statusUnknown -> {
                            if (uiState.isPolling) {
                                Text("Төлбөр шалгаж байна...", color = ReflexColors.TextSecondary, fontSize = 14.sp)
                            }
                        }

                        uiState.isFinalizingOrder -> {
                            ReflexLoadingSpinner(
                                color = ReflexColors.TextPrimary,
                                spinnerSize = 32.dp
                            )
                            Spacer(Modifier.height(12.dp))
                            Text("Захиалгыг баталгаажуулж байна...")
                        }

                        uiState.isPaid && uiState.error != null -> {
                            Text(
                                text = "Төлбөр амжилттай боловч захиалга баталгаажуулахад алдаа гарлаа.",
                                fontSize = 14.sp,
                                color = ReflexColors.TextSecondary,
                                textAlign = TextAlign.Center
                            )
                            Spacer(Modifier.height(16.dp))
                            Text(
                                text = uiState.error ?: "",
                                fontSize = 12.sp,
                                color = ReflexColors.TextSecondary,
                                textAlign = TextAlign.Center
                            )
                            Spacer(Modifier.height(16.dp))
                            QPayActionButton(
                                text = "Төлбөр шалгах",
                                onClick = { viewModel.retryStatusCheck() },
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(50.dp)
                            )
                            Spacer(Modifier.height(10.dp))
                            QPayActionButton(
                                text = "Захиалга дахин баталгаажуулах",
                                onClick = { viewModel.retryFinalizeOrder() },
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(50.dp)
                            )
                            Spacer(Modifier.height(10.dp))
                            QPayActionButton(
                                text = "Буцах",
                                onClick = { viewModel.cancel(onCancel) },
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(50.dp),
                                containerColor = ReflexColors.BackgroundSecondary,
                                contentColor = ReflexColors.TextSecondary
                            )
                        }

                        uiState.isClosed -> {
                            Text(
                                uiState.error.orEmpty(),
                                fontSize = 16.sp,
                                color = ReflexColors.TextSecondary
                            )
                            Spacer(Modifier.height(16.dp))
                            QPayActionButton(
                                text = "Буцах",
                                onClick = { viewModel.cancel(onCancel) },
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(50.dp),
                                containerColor = ReflexColors.BackgroundSecondary,
                                contentColor = ReflexColors.TextSecondary
                            )
                        }

                        uiState.error != null -> {
                            Text(
                                text = uiState.error ?: "",
                                fontSize = 14.sp,
                                color = ReflexColors.TextSecondary,
                                textAlign = TextAlign.Center
                            )
                            Spacer(Modifier.height(16.dp))
                            QPayActionButton(
                                text = "Дахин шалгах",
                                onClick = { viewModel.retryStatusCheck() },
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(50.dp)
                            )
                            Spacer(Modifier.height(10.dp))
                            QPayActionButton(
                                text = "Буцах",
                                onClick = { viewModel.cancel(onCancel) },
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(50.dp),
                                containerColor = ReflexColors.BackgroundSecondary,
                                contentColor = ReflexColors.TextSecondary
                            )
                        }

                        else -> {
                            val banks = uiState.deepLinks

                            QPayQrCard(
                                invoice = uiState.invoice,
                                modifier = Modifier.alpha(contentAlpha)
                            )

                            Spacer(Modifier.height(ReflexTheme.spacing.lg))

                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .alpha(contentAlpha)
                            ) {
                                QPaySectionLabel("БАНКНЫ АПП-ААР ТӨЛӨХ")
                                Spacer(Modifier.height(12.dp))

                                BoxWithConstraints(Modifier.fillMaxWidth()) {
                                    val columns = ((maxWidth + 12.dp) / 108.dp).toInt().coerceIn(1, 4)
                                    LazyVerticalGrid(
                                        columns = GridCells.Fixed(columns),
                                        contentPadding = PaddingValues(0.dp),
                                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                                        verticalArrangement = Arrangement.spacedBy(12.dp),
                                        userScrollEnabled = false,
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .height((((banks.size + columns - 1) / columns).coerceAtLeast(1) * 112 - 12).dp)
                                    ) {
                                        itemsIndexed(banks, key = { _, bank -> bank.name + bank.link }) { index, bank ->
                                            QPayBankCard(
                                                bank = bank,
                                                index = index,
                                                onClick = { viewModel.openBankApp(context, bank) }
                                            )
                                        }
                                    }
                                }
                            }

                            if (uiState.isPolling) {
                                PollingPill()
                            }

                            if (uiState.error != null) {
                                Text(
                                    text = uiState.error ?: "",
                                    color = ReflexColors.TextSecondary,
                                    fontSize = 12.sp,
                                    modifier = Modifier.padding(bottom = 8.dp)
                                )
                            }
                        }
                    }
                }
            }

            if (showsPinnedCancel) {
                QPayCancelTextButton(
                    onClick = { viewModel.cancel(onCancel) },
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .padding(horizontal = ReflexTheme.spacing.screenPadding)
                        .padding(top = ReflexTheme.spacing.sm, bottom = ReflexTheme.spacing.md)
                        .navigationBarsPadding()
                        .fillMaxWidth()
                )
            }
        }
    }
}

@Composable
private fun QPayActionButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    containerColor: Color = ReflexColors.TextPrimary,
    contentColor: Color = ReflexColors.BackgroundPrimary
) {
    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()
    val pressScale by animateFloatAsState(
        targetValue = if (isPressed) 0.97f else 1f,
        animationSpec = spring(stiffness = 800f, dampingRatio = 0.85f),
        label = "qpayActionPressScale"
    )

    Box(
        modifier = modifier
            .scale(pressScale)
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .background(containerColor)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            )
            .padding(horizontal = ReflexTheme.spacing.md),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text,
            color = contentColor,
            fontSize = 14.sp,
            fontWeight = FontWeight.Medium,
            textAlign = TextAlign.Center
        )
    }
}

@Composable
private fun QPayCancelTextButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()
    val pressScale by animateFloatAsState(
        targetValue = if (isPressed) 0.97f else 1f,
        animationSpec = spring(stiffness = 800f, dampingRatio = 0.85f),
        label = "qpayCancelPressScale"
    )

    Box(
        modifier = modifier
            .background(ReflexColors.BackgroundPrimary)
            .scale(pressScale)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            )
            .padding(vertical = ReflexTheme.spacing.md),
        contentAlignment = Alignment.Center
    ) {
        Text(
            "Цуцлах",
            color = ReflexColors.TextSecondary,
            fontSize = 14.sp
        )
    }
}

@Composable
private fun QPaySuccessState() {
    var appeared by remember { mutableStateOf(false) }
    val iconScale by animateFloatAsState(
        targetValue = if (appeared) 1f else 0f,
        animationSpec = spring(dampingRatio = 0.6f),
        label = "qpaySuccessIconScale"
    )
    val textAlpha by animateFloatAsState(
        targetValue = if (appeared) 1f else 0f,
        animationSpec = spring(),
        label = "qpaySuccessTextAlpha"
    )
    val textOffset by animateFloatAsState(
        targetValue = if (appeared) 0f else 20f,
        animationSpec = spring(),
        label = "qpaySuccessTextOffset"
    )

    LaunchedEffect(Unit) {
        appeared = true
    }

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xl)
    ) {
        Box(
            modifier = Modifier
                .size(140.dp)
                .scale(iconScale)
                .background(ReflexColors.Success.copy(alpha = 0.10f), CircleShape),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                Icons.Default.CheckCircle,
                contentDescription = null,
                tint = ReflexColors.Success,
                modifier = Modifier.size(80.dp)
            )
        }

        Column(
            modifier = Modifier
                .alpha(textAlpha)
                .offset(y = textOffset.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)
        ) {
            Text(
                "Төлбөр амжилттай!",
                fontFamily = PlayfairDisplay,
                fontSize = 28.sp,
                fontWeight = FontWeight.Normal,
                color = ReflexColors.TextPrimary,
                textAlign = TextAlign.Center
            )
            Text(
                "Захиалга үүсгэж байна...",
                fontSize = 14.sp,
                color = ReflexColors.TextSecondary,
                textAlign = TextAlign.Center
            )
        }
    }
}

@Composable
private fun QPayAmountCard(
    amount: String,
    remainingSeconds: Int,
    modifier: Modifier = Modifier
) {
    val mins = remainingSeconds / 60
    val secs = remainingSeconds % 60
    // Static urgency colors only; no pulsing (v2: nothing continuously
    // repainting). No red here: red is reserved for signal states.
    val timerColor = when {
        remainingSeconds > 300 -> ReflexColors.TextSecondary
        else -> ReflexColors.Warning
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.large))
            .background(ReflexColors.Surface)
            .border(
                1.dp,
                ReflexColors.Hairline,
                RoundedCornerShape(ReflexTheme.cornerRadius.large)
            )
            .padding(vertical = 28.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Text(amount, color = ReflexColors.TextPrimary, fontSize = 36.sp, fontWeight = FontWeight.Bold)
        Row(
            modifier = Modifier
                .clip(RoundedCornerShape(100.dp))
                .background(ReflexColors.Hairline.copy(alpha = 0.5f))
                .padding(horizontal = ReflexTheme.spacing.sm, vertical = 6.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                imageVector = Icons.Default.AccessTime,
                contentDescription = null,
                tint = timerColor,
                modifier = Modifier.size(12.dp)
            )
            Text(
                "%02d:%02d үлдсэн".format(mins, secs),
                color = timerColor,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium
            )
        }
    }
}

@Composable
private fun QPayQrCard(
    invoice: mn.reflex.core.domain.model.QPayInvoice?,
    modifier: Modifier = Modifier
) {
    val clipboard = LocalClipboardManager.current
    var copied by remember(invoice?.qrText) { mutableStateOf(false) }
    val qrImage = remember(invoice?.qrImage) {
        invoice?.qrImage?.decodeQrImage()
    }
    val hasQrContent = qrImage != null || !invoice?.qrText.isNullOrBlank()

    if (!hasQrContent) return

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        QPaySectionLabel("QPAY QR")
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(ReflexTheme.cornerRadius.large))
                .background(ReflexColors.BackgroundSecondary)
                .padding(ReflexTheme.spacing.lg),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            qrImage?.let {
                // QR stays on a white plate so scanners keep working on the dark theme.
                androidx.compose.foundation.Image(
                    bitmap = it.asImageBitmap(),
                    contentDescription = "QPay QR",
                    modifier = Modifier
                        .widthIn(max = 236.dp)
                        .fillMaxWidth()
                        .aspectRatio(1f)
                        .clip(RoundedCornerShape(ReflexTheme.cornerRadius.small))
                        .background(Color.White)
                        .padding(8.dp)
                )
            }
            Text(
                "Хэрэв банкны апп нээгдэхгүй бол энэ QR кодоор төлнө үү.",
                color = ReflexColors.TextSecondary,
                fontSize = 13.sp,
                textAlign = TextAlign.Center
            )
            if (!invoice?.qrText.isNullOrBlank()) {
                QPayQrCopyButton(
                    copied = copied,
                    onClick = {
                        clipboard.setText(AnnotatedString(invoice?.qrText.orEmpty()))
                        copied = true
                    }
                )
            }
        }
    }
}

@Composable
private fun QPayQrCopyButton(
    copied: Boolean,
    onClick: () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()
    val pressScale by animateFloatAsState(
        targetValue = if (isPressed) 0.97f else 1f,
        animationSpec = spring(stiffness = 800f, dampingRatio = 0.85f),
        label = "qpayQrCopyPressScale"
    )

    Box(
        modifier = Modifier
            .scale(pressScale)
            .clip(RoundedCornerShape(100.dp))
            .background(ReflexColors.BackgroundPrimary)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            )
            .padding(horizontal = ReflexTheme.spacing.md, vertical = ReflexTheme.spacing.sm),
        contentAlignment = Alignment.Center
    ) {
        Text(
            if (copied) "QPay код хуулсан" else "QPay код хуулах",
            color = ReflexColors.TextPrimary,
            fontSize = 13.sp,
            fontWeight = FontWeight.Medium
        )
    }
}

@Composable
private fun QPayBankCard(
    bank: QPayDeepLink,
    index: Int,
    onClick: () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()
    var appeared by remember(bank.name, bank.link) { mutableStateOf(false) }
    val scale by animateFloatAsState(
        targetValue = if (isPressed) 0.95f else 1f,
        animationSpec = spring(stiffness = 800f, dampingRatio = 0.85f),
        label = "qpayBankCardScale"
    )
    val cardAlpha by animateFloatAsState(
        targetValue = if (appeared) 1f else 0f,
        animationSpec = spring(),
        label = "qpayBankCardAlpha"
    )
    val cardOffset by animateFloatAsState(
        targetValue = if (appeared) 0f else 10f,
        animationSpec = spring(),
        label = "qpayBankCardOffset"
    )
    val haptic = LocalHapticFeedback.current

    LaunchedEffect(index, bank.name, bank.link) {
        delay(index * 50L)
        appeared = true
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .height(100.dp)
            .alpha(cardAlpha)
            .offset(y = cardOffset.dp)
            .scale(scale)
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .background(ReflexColors.BackgroundSecondary)
            .border(
                1.dp,
                ReflexColors.Hairline,
                RoundedCornerShape(ReflexTheme.cornerRadius.medium)
            )
            .clickable(
                interactionSource = interactionSource,
                indication = null
            ) {
                haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                onClick()
            }
            .padding(horizontal = 6.dp, vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        val localLogoRes = bankLocalLogoRes(bank.name)
        if (localLogoRes != null) {
            androidx.compose.foundation.Image(
                painter = painterResource(localLogoRes),
                contentDescription = bank.name,
                contentScale = ContentScale.Fit,
                modifier = Modifier
                    .size(56.dp)
                    .clip(RoundedCornerShape(12.dp))
            )
        } else if (!bank.logo.isNullOrBlank()) {
            CachedImage(
                url = bank.logo,
                contentDescription = bank.name,
                contentScale = ContentScale.Fit,
                modifier = Modifier
                    .size(56.dp)
                    .clip(RoundedCornerShape(12.dp))
            )
        } else {
            Box(
                modifier = Modifier
                    .size(56.dp)
                    .clip(CircleShape)
                    .background(bankFallbackColor(bank.name)),
                contentAlignment = Alignment.Center
            ) {
                Text(bankAbbreviation(bank.name), color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.Bold)
            }
        }
        Spacer(Modifier.height(6.dp))
        Text(
            bank.name,
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium,
            color = ReflexColors.TextPrimary,
            textAlign = TextAlign.Center,
            maxLines = 2
        )
    }
}

@Composable
private fun PollingPill() {
    var activeDot by remember { mutableStateOf(0) }

    LaunchedEffect(Unit) {
        while (true) {
            delay(400)
            activeDot = (activeDot + 1) % 3
        }
    }

    Row(
        modifier = Modifier
            .padding(vertical = 14.dp)
            .clip(CircleShape)
            .background(ReflexColors.Surface)
            .padding(horizontal = ReflexTheme.spacing.lg, vertical = ReflexTheme.spacing.sm),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        repeat(3) { index ->
            val isActive = activeDot == index
            val dotScale by animateFloatAsState(
                targetValue = if (isActive) 1.3f else 0.7f,
                label = "qpayPollingDotScale$index"
            )
            val dotAlpha by animateFloatAsState(
                targetValue = if (isActive) 1f else 0.4f,
                label = "qpayPollingDotAlpha$index"
            )
            Box(
                modifier = Modifier
                    .size(8.dp)
                    .scale(dotScale)
                    .alpha(dotAlpha)
                    .clip(CircleShape)
                    .background(ReflexColors.TextPrimary)
            )
        }
        Text("Төлбөр хүлээж байна...", color = ReflexColors.TextSecondary, fontSize = 14.sp)
    }
}

@Composable
private fun QPaySectionLabel(text: String) {
    Text(
        text,
        modifier = Modifier.fillMaxWidth(),
        fontSize = 11.sp,
        fontWeight = FontWeight.Medium,
        letterSpacing = 2.sp,
        color = ReflexColors.TextSecondary
    )
}

private fun String.decodeQrImage(): android.graphics.Bitmap? {
    return runCatching {
        val raw = substringAfter(",", this)
        val bytes = Base64.decode(raw, Base64.DEFAULT)
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
    }.getOrNull()
}

private fun bankAbbreviation(name: String): String {
    return when (name) {
        "Khan bank" -> "KB"
        "Golomt bank", "Golomt" -> "GB"
        "TDB", "Trade and Development bank" -> "TDB"
        "State bank", "State bank 2.0", "State bank 3.0" -> "SB"
        "XacBank", "Xac bank" -> "XB"
        "M bank" -> "MB"
        "Bogd bank" -> "BB"
        "Capitron bank" -> "CB"
        "Chinggis khaan bank" -> "CK"
        "Most Money", "Most money" -> "MM"
        "Social Pay" -> "SP"
        "Pocket" -> "PK"
        "Hi-Pay", "Hipay" -> "HP"
        "QPay wallet", "qPay wallet" -> "QP"
        else -> name.take(2).uppercase()
    }
}

private fun bankLocalLogoRes(name: String): Int? {
    return when (name) {
        "Khan bank" -> R.drawable.khanbank
        "Social Pay" -> R.drawable.socialpay
        "Trade and Development bank" -> R.drawable.tdbbank
        "State bank 3.0" -> R.drawable.statebank
        "Xac bank", "XacBank" -> R.drawable.xacbank
        "M bank" -> R.drawable.mbank
        "Bogd bank" -> R.drawable.bogdbank
        "Capitron bank" -> R.drawable.capitronbank
        "Chinggis khaan bank" -> R.drawable.ckbank
        "Most money", "Most Money" -> R.drawable.most
        "National investment bank" -> R.drawable.nibank
        "Trans bank" -> R.drawable.transbank
        "Monpay" -> R.drawable.monpay
        "Hipay", "Hi-Pay" -> R.drawable.hipay
        "qPay wallet", "QPay wallet" -> R.drawable.qpaywallet
        "Ard App" -> R.drawable.ardapp
        "Toki App" -> R.drawable.toki
        "Arig bank" -> R.drawable.arig
        "Happy Pay" -> R.drawable.tdbwallet
        else -> null
    }
}

private fun bankFallbackColor(name: String): Color {
    return when (name) {
        "Khan bank" -> Color(0xFF0066CC)
        "Golomt bank", "Golomt" -> Color(0xFFE21A1A)
        "TDB", "Trade and Development bank" -> Color(0xFF008066)
        "State bank", "State bank 2.0", "State bank 3.0" -> Color(0xFF335FAA)
        "XacBank", "Xac bank" -> Color(0xFFF29A00)
        "M bank" -> Color(0xFF980098)
        "Bogd bank" -> Color(0xFF00994D)
        "Capitron bank" -> Color(0xFF1A4D99)
        "Chinggis khaan bank" -> Color(0xFFCC9900)
        "Most Money", "Most money" -> Color(0xFF00B366)
        "Social Pay" -> Color(0xFF337FE6)
        "Pocket" -> Color(0xFFE64D4D)
        "Hi-Pay", "Hipay" -> Color(0xFF6633CC)
        "QPay wallet", "qPay wallet" -> Color(0xFF3399E6)
        else -> ReflexColors.Hairline
    }
}
