package mn.reflex.feature.checkout

import mn.reflex.core.common.findActivity
import android.content.Intent
import android.net.Uri
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.platform.LocalFocusManager
import kotlinx.coroutines.launch
import mn.reflex.core.designsystem.component.reflexClickable
import mn.reflex.core.designsystem.component.CouponSavingsRow
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items as lazyItems
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccessTime
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.LocalPhone
import androidx.compose.material.icons.filled.LocalShipping
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.Storefront
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import mn.reflex.core.designsystem.component.ReflexScreenScaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import mn.reflex.core.common.Constants
import mn.reflex.core.common.StorefrontInfo
import mn.reflex.core.designsystem.component.CachedImage
import mn.reflex.core.designsystem.component.ReflexAlertDialog
import mn.reflex.core.designsystem.component.ReflexBottomSheet
import mn.reflex.core.designsystem.component.ReflexIconAction
import mn.reflex.core.designsystem.component.ReflexLoadingSpinner
import mn.reflex.core.designsystem.component.ReflexScreenTopBar
import mn.reflex.core.designsystem.component.reflexClickable
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme
import mn.reflex.core.domain.model.BoxfoxDistrict
import mn.reflex.core.domain.model.BoxfoxHoroo
import mn.reflex.core.domain.model.CartItem
import mn.reflex.core.domain.model.DeliveryOption

@Composable
fun CheckoutScreen(
    viewModel: CheckoutViewModel,
    onBack: () -> Unit,
    onPayment: (orderId: String, amount: Long) -> Unit,
    onOpenOrder: (orderId: String) -> Unit = {}
) {
    val uiState by viewModel.uiState.collectAsState()
    val summary = uiState.pricedSummary
    val context = LocalContext.current
    val activity = context.findActivity()
    val haptic = LocalHapticFeedback.current
    val apartmentParts = remember(uiState.apartment) {
        parseCheckoutApartmentParts(uiState.apartment)
    }

    LaunchedEffect(uiState.items, uiState.summary.total, uiState.isBuyNowCheckout) {
        viewModel.trackCheckoutAppeared()
    }

    LaunchedEffect(uiState.invoice) {
        uiState.invoice?.let {
            val orderId = uiState.orderId ?: return@let
            val amount = uiState.paymentAmount ?: return@let
            onPayment(orderId, amount)
            viewModel.consumeInvoiceNavigation()
        }
    }

    // earlier_order_paid: that order is paid, so show it instead of an error.
    LaunchedEffect(uiState.earlierPaidOrderId) {
        val orderId = uiState.earlierPaidOrderId ?: return@LaunchedEffect
        viewModel.consumeEarlierPaidOrder()
        onOpenOrder(orderId)
    }

    LaunchedEffect(uiState.phoneVerificationWarningEvent) {
        if (uiState.phoneVerificationWarningEvent > 0) {
            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
        }
    }

    var showItems by rememberSaveable { mutableStateOf(false) }
    var showRecipient by rememberSaveable { mutableStateOf(false) }
    var showAddress by rememberSaveable { mutableStateOf(false) }
    val scroll = rememberScrollState()
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val addressMissing = uiState.deliveryOption == DeliveryOption.DELIVERY &&
        (uiState.districtId == null || uiState.horooId == null || uiState.building.isBlank() ||
            apartmentParts.entrance.isBlank() || apartmentParts.floor.isBlank() || apartmentParts.unit.isBlank())
    val leaveCheckout = {
        focus.clearFocus()
        viewModel.trackCheckoutAbandoned()
        onBack()
    }
    if (uiState.quoteState.failed && !uiState.isLoading) {
        ReflexAlertDialog(
            title = "Купон",
            message = "Купон шалгаж чадсангүй.",
            confirmText = "Дахин шалгах",
            onConfirm = viewModel::retryQuote,
            dismissText = "Буцах",
            onDismissAction = leaveCheckout,
            onDismissRequest = leaveCheckout
        )
    }
    ReflexScreenScaffold(
        modifier = Modifier.imePadding(),
        topBar = { ReflexScreenTopBar(title = "", onBack = leaveCheckout) }
    ) { padding ->
        Column(Modifier.testTag("checkout-delivery-${uiState.deliveryOption.name.lowercase()}")
            .fillMaxSize().wrapContentWidth(Alignment.CenterHorizontally).widthIn(max = 640.dp)
            .padding(padding).verticalScroll(scroll)
            .padding(start = ReflexTheme.spacing.screenPadding, end = ReflexTheme.spacing.screenPadding, top = 20.dp, bottom = 100.dp)) {
            Text("Хүргэлт ба төлбөр", fontSize = 20.sp, fontWeight = FontWeight.Bold,
                color = ReflexColors.TextPrimary, modifier = Modifier.padding(bottom = 16.dp))
            HorizontalDivider(color = ReflexColors.Hairline)
            CheckoutDisclosure("БАРАА", "${uiState.items.size} бараа · ${summary.displaySubtotal}",
                showItems, { showItems = !showItems }, testTag = "checkout-items") {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .border(1.dp, ReflexColors.Hairline)
                    .background(ReflexColors.BackgroundPrimary)
                    .padding(ReflexTheme.spacing.md),
                verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)
            ) {
                uiState.items.forEach { item ->
                    val isBuyNow = uiState.isBuyNowCheckout
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = if (isBuyNow) Alignment.Top else Alignment.CenterVertically
                    ) {
                        CachedImage(
                            url = item.productImageUrl,
                            contentDescription = null,
                            modifier = Modifier
                                .size(
                                    width = if (isBuyNow) 80.dp else 50.dp,
                                    height = if (isBuyNow) 100.dp else 60.dp
                                )
                                .clip(RoundedCornerShape(ReflexTheme.cornerRadius.small))
                        )
                        Spacer(Modifier.width(if (isBuyNow) ReflexTheme.spacing.md else ReflexTheme.spacing.sm))
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .then(if (isBuyNow) Modifier.height(100.dp) else Modifier)
                        ) {
                            Text(
                                item.productName,
                                fontSize = if (isBuyNow) 15.sp else 13.sp,
                                fontWeight = FontWeight.Medium,
                                color = ReflexColors.TextPrimary,
                                maxLines = if (isBuyNow) 2 else 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Text(
                                if (isBuyNow) {
                                    "Хэмжээ: ${item.size.displayName}"
                                } else {
                                    checkoutVariantDescription(item)
                                },
                                fontSize = if (isBuyNow) 13.sp else 12.sp,
                                color = ReflexColors.TextSecondary
                            )
                            if (isBuyNow) {
                                Spacer(Modifier.weight(1f))
                                BuyNowPriceRow(item = item)
                            }
                        }
                        if (!isBuyNow) {
                            Text(
                                item.displayTotalPrice,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = ReflexColors.TextPrimary
                            )
                        }
                    }
                }
            }


            }
            CheckoutDisclosure("ХҮЛЭЭН АВАГЧ", uiState.phone.ifBlank { "Утасны дугаараа оруулна уу" },
                showRecipient, { showRecipient = !showRecipient }, incomplete = !viewModel.isPhoneVerified,
                testTag = "checkout-recipient") {
            CheckoutPhoneVerificationField(
                value = uiState.phone,
                onValueChange = viewModel::updatePhone,
                placeholder = "Утасны дугаар",
                prefix = "+976",
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
                trailingIcon = {
                    when {
                        viewModel.isPhoneVerified -> {
                            Icon(
                                imageVector = Icons.Default.CheckCircle,
                                contentDescription = "Баталгаажсан",
                                tint = ReflexColors.Success,
                                modifier = Modifier.size(14.dp)
                            )
                        }
                        uiState.phone.length == Constants.PHONE_LENGTH &&
                            uiState.phoneVerificationState != PhoneVerificationState.CODE_SENT -> {
                            CheckoutInlineAction(
                                onClick = { activity?.let(viewModel::sendOtp) },
                                enabled = activity != null && !uiState.isOtpLoading,
                                modifier = Modifier.testTag("checkout-send-otp")
                            ) {
                                if (uiState.isOtpLoading && uiState.phoneVerificationState != PhoneVerificationState.CODE_SENT) {
                                    ReflexLoadingSpinner(
                                        color = ReflexColors.TextPrimary,
                                        spinnerSize = 16.dp
                                    )
                                } else {
                                    Text(
                                        "Баталгаажуулах",
                                        color = ReflexColors.TextPrimary,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.SemiBold
                                    )
                                }
                            }
                        }
                    }
                },
                modifier = Modifier.fillMaxWidth()
            )

            if (viewModel.isPhoneVerified) {
                Text(
                    text = "Баталгаажсан",
                    color = ReflexColors.TextSecondary,
                    fontSize = 12.sp,
                    modifier = Modifier.padding(top = 6.dp)
                )
            }

            if (uiState.phoneVerificationState == PhoneVerificationState.CODE_SENT) {
                Spacer(Modifier.height(8.dp))
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 56.dp)
                        .border(1.dp, ReflexColors.Hairline)
                        .background(ReflexColors.BackgroundPrimary)
                        .padding(horizontal = ReflexTheme.spacing.md),
                    horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    BasicTextField(
                        value = uiState.otp,
                        onValueChange = viewModel::updateOtp,
                        singleLine = true,
                        textStyle = TextStyle(
                            fontSize = 14.sp,
                            color = ReflexColors.TextPrimary
                        ),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        cursorBrush = SolidColor(ReflexColors.TextPrimary),
                        modifier = Modifier
                            .testTag("checkout-otp")
                            .weight(1f)
                            .padding(vertical = ReflexTheme.spacing.sm),
                        decorationBox = { innerTextField ->
                            Box(modifier = Modifier.fillMaxWidth()) {
                                if (uiState.otp.isBlank()) {
                                    Text("Код", fontSize = 14.sp, color = ReflexColors.TextSecondary)
                                }
                                innerTextField()
                            }
                        }
                    )

                    CheckoutInlineAction(
                        onClick = viewModel::verifyOtp,
                        enabled = uiState.otp.length == Constants.OTP_LENGTH && !uiState.isOtpLoading,
                        modifier = Modifier.testTag("checkout-verify-otp")
                    ) {
                        if (uiState.isOtpLoading) {
                            ReflexLoadingSpinner(
                                color = ReflexColors.TextPrimary,
                                spinnerSize = 16.dp
                            )
                        } else {
                            Text(
                                "Батлах",
                                color = ReflexColors.TextPrimary,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                    }
                }

                if (uiState.resendCountdown > 0) {
                    Text(
                        text = "Дахин ${uiState.resendCountdown}с",
                        color = ReflexColors.TextSecondary,
                        fontSize = 12.sp,
                        modifier = Modifier.padding(top = 6.dp)
                    )
                } else {
                    CheckoutInlineAction(
                        onClick = { activity?.let(viewModel::sendOtp) },
                        enabled = activity != null && !uiState.isOtpLoading,
                        modifier = Modifier.padding(top = 6.dp)
                    ) {
                        Text("Дахин илгээх", color = ReflexColors.TextPrimary)
                    }
                }
            }

            if (uiState.verificationError != null) {
                Text(
                    uiState.verificationError!!,
                    color = ReflexColors.TextSecondary,
                    fontSize = 12.sp,
                    modifier = Modifier.padding(top = 6.dp)
                )
            }


            }
            CheckoutDisclosure(if (uiState.deliveryOption == DeliveryOption.DELIVERY) "ХАЯГ" else "ДЭЛГҮҮРЭЭС АВАХ",
                if (uiState.deliveryOption == DeliveryOption.DELIVERY)
                    listOf(uiState.district, uiState.khoroo, uiState.building).filter { it.isNotBlank() }.joinToString(", ").ifBlank { "Хаягаа оруулна уу" }
                else StorefrontInfo.ADDRESS,
                showAddress, { showAddress = !showAddress }, incomplete = addressMissing, testTag = "checkout-address") {
            if (uiState.deliveryOption == DeliveryOption.DELIVERY) {
                if (uiState.isMetadataLoading) {
                    CheckoutFieldCard(title = "Байршлын мэдээлэл") {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            ReflexLoadingSpinner(
                                color = ReflexColors.TextPrimary,
                                spinnerSize = 18.dp
                            )
                            Spacer(Modifier.width(10.dp))
                            Text("Дүүрэг, хорооны мэдээлэл ачаалж байна", fontSize = 12.sp, color = ReflexColors.TextSecondary)
                        }
                    }
                    Spacer(Modifier.height(12.dp))
                }

                var showsDistrictSheet by remember { mutableStateOf(false) }
                CheckoutSelectorCard(
                    title = "Дүүрэг",
                    value = uiState.district,
                    placeholder = "Дүүрэг сонгох",
                    modifier = Modifier.fillMaxWidth(),
                    enabled = uiState.districts.isNotEmpty(),
                    onClick = { showsDistrictSheet = true }
                )
                if (showsDistrictSheet) {
                    CheckoutSelectionSheet(
                        title = "Дүүрэг сонгох",
                        options = uiState.districts,
                        selectedName = uiState.district,
                        optionName = BoxfoxDistrict::name,
                        onDismiss = { showsDistrictSheet = false },
                        onSelect = { district ->
                            viewModel.updateDistrict(district)
                            showsDistrictSheet = false
                        }
                    )
                }

                Spacer(Modifier.height(12.dp))

                var showsHorooSheet by remember { mutableStateOf(false) }
                CheckoutSelectorCard(
                    title = "Хороо",
                    value = uiState.khoroo,
                    placeholder = if (uiState.districtId == null) "Эхлээд дүүрэг сонгоно уу" else "Хороо сонгох",
                    modifier = Modifier.fillMaxWidth(),
                    enabled = uiState.districtId != null,
                    onClick = { showsHorooSheet = true }
                )
                if (showsHorooSheet) {
                    CheckoutSelectionSheet(
                        title = "Хороо сонгох",
                        options = uiState.availableHoroos,
                        selectedName = uiState.khoroo,
                        optionName = BoxfoxHoroo::name,
                        onDismiss = { showsHorooSheet = false },
                        onSelect = { horoo ->
                            viewModel.updateKhoroo(horoo)
                            showsHorooSheet = false
                        }
                    )
                }

                Spacer(Modifier.height(12.dp))

                CheckoutTextInput(
                    title = "Байр, гудамж",
                    value = uiState.building,
                    onValueChange = viewModel::updateBuilding,
                    placeholder = "Жишээ: 3-р хороолол, 24-р байр",
                    modifier = Modifier.fillMaxWidth()
                )

                Spacer(Modifier.height(12.dp))

                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    CompactCheckoutTextInput(
                        title = "Орц",
                        value = apartmentParts.entrance,
                        onValueChange = {
                            viewModel.updateApartment(
                                composeCheckoutApartment(
                                    entrance = it,
                                    floor = apartmentParts.floor,
                                    unit = apartmentParts.unit
                                )
                            )
                        },
                        placeholder = "2",
                        modifier = Modifier.weight(1f)
                    )
                    CompactCheckoutTextInput(
                        title = "Давхар",
                        value = apartmentParts.floor,
                        onValueChange = {
                            viewModel.updateApartment(
                                composeCheckoutApartment(
                                    entrance = apartmentParts.entrance,
                                    floor = it,
                                    unit = apartmentParts.unit
                                )
                            )
                        },
                        placeholder = "5",
                        modifier = Modifier.weight(1f)
                    )
                    CompactCheckoutTextInput(
                        title = "Тоот",
                        value = apartmentParts.unit,
                        onValueChange = {
                            viewModel.updateApartment(
                                composeCheckoutApartment(
                                    entrance = apartmentParts.entrance,
                                    floor = apartmentParts.floor,
                                    unit = it
                                )
                            )
                        },
                        placeholder = "18",
                        modifier = Modifier.weight(1f)
                    )
                }
            } else {
                PickupStoreCard(
                    onOpenGoogleMaps = {
                        runCatching {
                            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(StorefrontInfo.GOOGLE_MAPS_URL)))
                        }
                    },
                    onCallStore = {
                        runCatching {
                            context.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:${StorefrontInfo.PHONE}")))
                        }
                    }
                )
            }

            if (uiState.deliveryOption == DeliveryOption.DELIVERY) {
                Spacer(Modifier.height(12.dp))

                CheckoutTextInput(
                    title = "Нэмэлт тэмдэглэл",
                    value = uiState.notes,
                    onValueChange = viewModel::updateNotes,
                    placeholder = "Жишээ: жижүүр дээр үлдээнэ үү",
                    modifier = Modifier.fillMaxWidth()
                )
            }


            }
            CheckoutStaticRow("ХҮРГЭЛТ", if (uiState.deliveryOption == DeliveryOption.DELIVERY)
                "Boxfox · 1-3 ажлын өдөр · ${uiState.summary.displayDeliveryFee}" else "Дэлгүүрээс авах · үнэгүй")
            CheckoutStaticRow("ТӨЛБӨР", "QPay")
            if (uiState.items.any { it.preorder != null }) {
                Text("Урьдчилсан захиалга: бараа ирсний дараа хүргэнэ.", fontSize = 12.sp,
                    color = ReflexColors.TextSecondary,
                    modifier = Modifier.padding(vertical = 12.dp).fillMaxWidth().border(1.dp, ReflexColors.Hairline).padding(12.dp))
            }
            PaymentSummarySection(summary.displaySubtotal, summary.displayDeliveryFee, summary.displayTotal, summary.displayCouponSavings)
            uiState.error?.let { Text(it, color = ReflexColors.TextSecondary, modifier = Modifier.padding(vertical = 12.dp)) }
            if (uiState.canRetryPayment && !uiState.isLoading) {
                Text("Дахин оролдох", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = ReflexColors.TextPrimary,
                    textDecoration = TextDecoration.Underline,
                    modifier = Modifier.testTag("checkout-retry").reflexClickable(onClick = viewModel::proceedToPayment)
                        .padding(vertical = 6.dp))
            }
            CheckoutPaymentButton(onClick = {
                focus.clearFocus()
                if (!viewModel.isPhoneVerified || addressMissing) {
                    if (!viewModel.isPhoneVerified) showRecipient = true
                    if (addressMissing) showAddress = true
                    scope.launch { scroll.animateScrollTo(0) }
                }
                viewModel.proceedToPayment()
            }, enabled = !uiState.isLoading && uiState.quoteState.couponIds != null, isLoading = uiState.isLoading,
                modifier = Modifier.padding(top = 23.dp).fillMaxWidth().height(58.dp))
        }
    }
}

@Composable
private fun CheckoutDisclosure(label: String, value: String, expanded: Boolean, onToggle: () -> Unit,
    incomplete: Boolean = false, testTag: String, content: @Composable () -> Unit) {
    Column {
        Column(Modifier.fillMaxWidth().testTag(testTag).reflexClickable(onClick = onToggle)
            .padding(top = 17.dp, bottom = 19.dp), verticalArrangement = Arrangement.spacedBy(9.dp)) {
            Text(label, fontSize = 12.sp, letterSpacing = 1.2.sp, color = ReflexColors.TextSecondary)
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(value, fontSize = 16.sp, color = ReflexColors.TextPrimary, maxLines = 1,
                    overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                if (incomplete) Box(Modifier.size(8.dp).background(ReflexColors.BrandRed, CircleShape))
            }
        }
        if (expanded) Column(Modifier.padding(bottom = 16.dp)) { content() }
        HorizontalDivider(thickness = 1.dp, color = ReflexColors.Hairline)
    }
}

@Composable
private fun CheckoutStaticRow(label: String, value: String) {
    Column(Modifier.fillMaxWidth().padding(top = 17.dp, bottom = 19.dp), verticalArrangement = Arrangement.spacedBy(9.dp)) {
        Text(label, fontSize = 12.sp, letterSpacing = 1.2.sp, color = ReflexColors.TextSecondary)
        Text(value, fontSize = 16.sp, color = ReflexColors.TextPrimary)
    }
    HorizontalDivider(thickness = 1.dp, color = ReflexColors.Hairline)
}

@Composable
private fun BuyNowPriceRow(item: CartItem) {
    val originalPrice = item.displayOriginalTotalPrice

    if (item.hasDiscount && originalPrice != null) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                item.displayTotalPrice,
                fontSize = 16.sp,
                fontWeight = FontWeight.Bold,
                color = ReflexColors.TextPrimary
            )
            Text(
                originalPrice,
                fontSize = 13.sp,
                color = ReflexColors.TextSecondary,
                textDecoration = TextDecoration.LineThrough
            )
        }
    } else {
        Text(
            item.displayTotalPrice,
            fontSize = 16.sp,
            fontWeight = FontWeight.Bold,
            color = ReflexColors.TextPrimary
        )
    }
}

@Composable
private fun CheckoutInlineAction(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    content: @Composable () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }

    Box(
        modifier = modifier
            .alpha(if (enabled) 1f else 0.35f)
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.small))
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                enabled = enabled,
                onClick = onClick
            )
            .padding(horizontal = ReflexTheme.spacing.xs, vertical = ReflexTheme.spacing.xs),
        contentAlignment = Alignment.Center
    ) {
        content()
    }
}

@Composable
private fun CheckoutPhoneVerificationField(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    prefix: String,
    keyboardOptions: KeyboardOptions,
    trailingIcon: (@Composable () -> Unit)?,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier,
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)
    ) {
        Text(
            "Утасны баталгаажуулалт",
            fontSize = 12.sp,
            fontWeight = FontWeight.Medium,
            color = ReflexColors.TextSecondary
        )

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 56.dp)
                .background(
                    ReflexColors.BackgroundSecondary,
                    RoundedCornerShape(ReflexTheme.cornerRadius.medium)
                ),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                prefix,
                fontSize = 14.sp,
                color = ReflexColors.TextSecondary,
                modifier = Modifier.padding(start = ReflexTheme.spacing.md)
            )

            BasicTextField(
                value = value,
                onValueChange = onValueChange,
                modifier = Modifier
                    .testTag("checkout-phone")
                    .weight(1f)
                    .padding(
                        start = ReflexTheme.spacing.sm,
                        top = ReflexTheme.spacing.md,
                        bottom = ReflexTheme.spacing.md
                    ),
                textStyle = TextStyle(
                    color = ReflexColors.TextPrimary,
                    fontSize = 14.sp
                ),
                keyboardOptions = keyboardOptions,
                cursorBrush = SolidColor(ReflexColors.TextPrimary),
                singleLine = true,
                decorationBox = { innerTextField ->
                    Box {
                        if (value.isBlank()) {
                            Text(placeholder, fontSize = 14.sp, color = ReflexColors.TextSecondary)
                        }
                        innerTextField()
                    }
                }
            )

            if (trailingIcon != null) {
                Box(
                    modifier = Modifier.padding(end = ReflexTheme.spacing.md),
                    contentAlignment = Alignment.Center
                ) {
                    trailingIcon()
                }
            }
        }
    }
}

@Composable
private fun CheckoutPaymentButton(
    onClick: () -> Unit,
    enabled: Boolean,
    isLoading: Boolean,
    modifier: Modifier = Modifier
) {
    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()
    val canClick = enabled && !isLoading
    val pressScale by animateFloatAsState(
        targetValue = if (canClick && isPressed) 0.98f else 1f,
        animationSpec = spring(stiffness = 800f, dampingRatio = 0.85f),
        label = "checkoutPaymentPressScale"
    )

    Row(
        modifier = modifier
            .testTag("checkout-pay")
            .scale(pressScale)
            .border(1.dp, ReflexColors.Hairline)
            .background(if (enabled) ReflexColors.TextPrimary else ReflexColors.ReflexGray)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                enabled = canClick,
                onClick = onClick
            ),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (isLoading) {
            ReflexLoadingSpinner(
                color = ReflexColors.BackgroundPrimary,
                spinnerSize = 20.dp
            )
            Spacer(Modifier.width(8.dp))
        }
        Text(
            if (isLoading) "Боловсруулж байна..." else "Төлөх",
            color = ReflexColors.BackgroundPrimary,
            fontSize = 17.sp,
            fontWeight = FontWeight.Normal,
            letterSpacing = 0.sp
        )
    }
}

@Composable
private fun PaymentSummarySection(
    subtotal: String,
    deliveryFee: String,
    total: String,
    couponSavings: String?
) {
    Column(Modifier.padding(top = 20.dp, bottom = 15.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        SummaryRow("Барааны дүн", subtotal)
        SummaryRow("Хүргэлт", deliveryFee)
        CouponSavingsRow(couponSavings)
        Spacer(Modifier.height(6.dp))
        SummaryRow("Нийт", total, isBold = true)
    }
}

@Composable
private fun SummaryRow(
    label: String,
    value: String,
    isBold: Boolean = false
) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(
            label,
            color = if (isBold) ReflexColors.TextPrimary else ReflexColors.TextSecondary,
            fontSize = if (isBold) 17.sp else 15.sp,
            fontWeight = if (isBold) FontWeight.SemiBold else FontWeight.Normal
        )
        Text(
            value,
            color = if (isBold) ReflexColors.TextPrimary else ReflexColors.TextSecondary,
            fontSize = if (isBold) 17.sp else 15.sp,
            fontWeight = if (isBold) FontWeight.Bold else FontWeight.Normal
        )
    }
}

@Composable
private fun CheckoutSelectorCard(
    title: String,
    value: String,
    placeholder: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    onClick: () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }

    CheckoutFieldCard(title = title, modifier = modifier) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 44.dp)
                .clickable(
                    interactionSource = interactionSource,
                    indication = null,
                    enabled = enabled,
                    onClick = onClick
                ),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = value.ifBlank { placeholder },
                fontSize = 14.sp,
                color = if (value.isBlank() || !enabled) ReflexColors.TextSecondary else ReflexColors.TextPrimary,
                modifier = Modifier.weight(1f)
            )
            Icon(
                imageVector = Icons.Default.KeyboardArrowDown,
                contentDescription = null,
                tint = ReflexColors.TextSecondary,
                modifier = Modifier.size(18.dp)
            )
        }
    }
}

@Composable
private fun CheckoutTextInput(
    title: String,
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
    prefix: String? = null,
    trailingIcon: (@Composable () -> Unit)? = null,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
    minLines: Int = 1
) {
    val focusRequester = remember { FocusRequester() }
    val keyboardController = LocalSoftwareKeyboardController.current
    val interactionSource = remember { MutableInteractionSource() }

    CheckoutFieldCard(title = title, modifier = modifier) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = if (minLines > 1) 64.dp else 32.dp)
                .clickable(
                    interactionSource = interactionSource,
                    indication = null
                ) {
                    focusRequester.requestFocus()
                    keyboardController?.show()
                },
            verticalAlignment = if (minLines > 1) Alignment.Top else Alignment.CenterVertically
        ) {
            if (prefix != null) {
                Text(
                    prefix,
                    fontSize = 14.sp,
                    color = ReflexColors.TextSecondary,
                    modifier = Modifier.padding(end = 8.dp)
                )
            }
            BasicTextField(
                value = value,
                onValueChange = onValueChange,
                modifier = Modifier
                    .weight(1f)
                    .focusRequester(focusRequester)
                    .padding(top = if (minLines > 1) 2.dp else 0.dp),
                textStyle = androidx.compose.ui.text.TextStyle(
                    color = ReflexColors.TextPrimary,
                    fontSize = 14.sp
                ),
                keyboardOptions = keyboardOptions,
                cursorBrush = SolidColor(ReflexColors.TextPrimary),
                minLines = minLines,
                decorationBox = { innerTextField ->
                    Box {
                        if (value.isBlank()) {
                            Text(placeholder, fontSize = 14.sp, color = ReflexColors.TextSecondary)
                        }
                        innerTextField()
                    }
                }
            )
            if (trailingIcon != null) {
                Spacer(Modifier.width(8.dp))
                trailingIcon()
            }
        }
    }
}

@Composable
private fun CompactCheckoutTextInput(
    title: String,
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier
) {
    val focusRequester = remember { FocusRequester() }
    val keyboardController = LocalSoftwareKeyboardController.current
    val interactionSource = remember { MutableInteractionSource() }

    CheckoutFieldCard(title = title, modifier = modifier, compact = true) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 32.dp)
                .clickable(
                    interactionSource = interactionSource,
                    indication = null
                ) {
                    focusRequester.requestFocus()
                    keyboardController?.show()
                },
            contentAlignment = Alignment.CenterStart
        ) {
            BasicTextField(
                value = value,
                onValueChange = { onValueChange(it.filter(Char::isDigit).take(4)) },
                modifier = Modifier
                    .fillMaxWidth()
                    .focusRequester(focusRequester),
                textStyle = androidx.compose.ui.text.TextStyle(
                    color = ReflexColors.TextPrimary,
                    fontSize = 14.sp
                ),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                cursorBrush = SolidColor(ReflexColors.TextPrimary),
                singleLine = true,
                decorationBox = { innerTextField ->
                    Box(contentAlignment = Alignment.CenterStart) {
                        if (value.isBlank()) {
                            Text(placeholder, fontSize = 14.sp, color = ReflexColors.TextSecondary)
                        }
                        innerTextField()
                    }
                }
            )
        }
    }
}

@Composable
private fun <Option> CheckoutSelectionSheet(
    title: String,
    options: List<Option>,
    selectedName: String,
    optionName: (Option) -> String,
    onDismiss: () -> Unit,
    onSelect: (Option) -> Unit
) {
    ReflexBottomSheet(onDismissRequest = onDismiss) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(bottom = ReflexTheme.spacing.md)
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = ReflexTheme.spacing.screenPadding)
                    .padding(bottom = ReflexTheme.spacing.sm),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    title,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = ReflexColors.TextPrimary
                )
                CheckoutInlineAction(
                    onClick = onDismiss,
                    modifier = Modifier.align(Alignment.CenterEnd)
                ) {
                    Text("Хаах", color = ReflexColors.TextPrimary)
                }
            }

            LazyColumn(modifier = Modifier.heightIn(max = 420.dp)) {
                lazyItems(options) { option ->
                    val name = optionName(option)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .reflexClickable { onSelect(option) }
                            .padding(horizontal = ReflexTheme.spacing.screenPadding, vertical = 14.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            name,
                            fontSize = 15.sp,
                            color = ReflexColors.TextPrimary,
                            modifier = Modifier.weight(1f)
                        )
                        if (name == selectedName) {
                            Icon(
                                imageVector = Icons.Default.Check,
                                contentDescription = null,
                                tint = ReflexColors.TextPrimary,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun DeliveryOptionSummaryCard(deliveryOption: DeliveryOption) {
    val isDelivery = deliveryOption == DeliveryOption.DELIVERY
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(ReflexColors.BackgroundSecondary, RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .padding(ReflexTheme.spacing.md),
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.xs)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(
                imageVector = if (isDelivery) Icons.Default.LocalShipping else Icons.Default.Storefront,
                contentDescription = null,
                tint = ReflexColors.TextPrimary,
                modifier = Modifier.size(16.dp)
            )
            Spacer(Modifier.width(8.dp))
            Column {
                Text(
                    if (isDelivery) "Хүргэлтийн төлбөр: 6,000₮" else "Дэлгүүрээс авах: үнэгүй",
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    color = ReflexColors.TextPrimary
                )
                Spacer(Modifier.height(3.dp))
                Text(
                    StorefrontInfo.DELIVERY_ESTIMATE,
                    fontSize = 12.sp,
                    color = ReflexColors.TextSecondary
                )
            }
        }
    }
}

@Composable
private fun PickupStoreCard(
    onOpenGoogleMaps: () -> Unit,
    onCallStore: () -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(ReflexColors.BackgroundSecondary, RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .padding(ReflexTheme.spacing.md),
        verticalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Default.Storefront, contentDescription = null, tint = ReflexColors.TextPrimary, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(8.dp))
            Text(StorefrontInfo.PICKUP_LABEL, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = ReflexColors.TextPrimary)
        }
        Text(
            "Захиалга баталгаажсаны дараа ажлын цагаар дэлгүүр дээрээс авна.",
            fontSize = 13.sp,
            lineHeight = 18.sp,
            color = ReflexColors.TextSecondary
        )
        PickupInfoRow(icon = Icons.Default.LocationOn, title = "Хаяг", value = StorefrontInfo.ADDRESS)
        PickupInfoRow(icon = Icons.Default.AccessTime, title = "Ажлын цаг", value = StorefrontInfo.BUSINESS_HOURS)
        PickupInfoRow(icon = Icons.Default.LocalPhone, title = "Утас", value = StorefrontInfo.PHONE)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            PickupStoreActionButton(
                text = "Google Maps",
                onClick = onOpenGoogleMaps,
                backgroundColor = ReflexColors.TextPrimary,
                contentColor = ReflexColors.BackgroundPrimary,
                modifier = Modifier
                    .weight(1f)
                    .height(44.dp)
            )
            PickupStoreActionButton(
                text = "Залгах",
                onClick = onCallStore,
                backgroundColor = ReflexColors.BackgroundPrimary,
                contentColor = ReflexColors.TextPrimary,
                modifier = Modifier
                    .weight(1f)
                    .height(44.dp)
            )
        }
    }
}

@Composable
private fun PickupStoreActionButton(
    text: String,
    onClick: () -> Unit,
    backgroundColor: Color,
    contentColor: Color,
    modifier: Modifier = Modifier
) {
    val interactionSource = remember { MutableInteractionSource() }
    val isPressed by interactionSource.collectIsPressedAsState()
    val pressScale by animateFloatAsState(
        targetValue = if (isPressed) 0.97f else 1f,
        animationSpec = spring(stiffness = 800f, dampingRatio = 0.85f),
        label = "pickupStoreActionPressScale"
    )

    Box(
        modifier = modifier
            .scale(pressScale)
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.small))
            .background(backgroundColor)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            ),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text,
            color = contentColor,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold
        )
    }
}

@Composable
private fun PickupInfoRow(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    title: String,
    value: String
) {
    Row(verticalAlignment = Alignment.Top) {
        Icon(icon, contentDescription = null, tint = ReflexColors.TextPrimary, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(10.dp))
        Column {
            Text(title, fontSize = 12.sp, color = ReflexColors.TextSecondary)
            Spacer(Modifier.height(2.dp))
            Text(value, fontSize = 14.sp, color = ReflexColors.TextPrimary, lineHeight = 19.sp)
        }
    }
}

@Composable
private fun CheckoutFieldCard(
    title: String,
    modifier: Modifier = Modifier,
    compact: Boolean = false,
    content: @Composable () -> Unit
) {
    val shape = RoundedCornerShape(ReflexTheme.cornerRadius.medium)
    Column(
        modifier = modifier
            .fillMaxWidth()
            .background(ReflexColors.BackgroundSecondary, shape)
            .border(1.dp, ReflexColors.Hairline, shape)
            .padding(
                horizontal = ReflexTheme.spacing.md,
                vertical = if (compact) ReflexTheme.spacing.sm else ReflexTheme.spacing.md
            ),
        verticalArrangement = Arrangement.spacedBy(if (compact) 6.dp else ReflexTheme.spacing.xs)
    ) {
        Text(
            title,
            fontSize = if (compact) 11.sp else 12.sp,
            fontWeight = FontWeight.Medium,
            color = ReflexColors.TextSecondary
        )
        content()
    }
}

private data class CheckoutApartmentParts(
    val entrance: String = "",
    val floor: String = "",
    val unit: String = ""
)

private fun checkoutVariantDescription(item: CartItem): String {
    val color = item.color?.takeIf { it.isNotBlank() }
    return if (color != null) {
        "Хэмжээ: ${item.size.displayName} · Өнгө: $color × ${item.quantity}"
    } else {
        "Хэмжээ: ${item.size.displayName} × ${item.quantity}"
    }
}

private fun parseCheckoutApartmentParts(value: String): CheckoutApartmentParts {
    val parts = value.split(",").map { it.trim() }
    val digitParts = parts.map { it.digitsOnly() }.filter { it.isNotEmpty() }
    return CheckoutApartmentParts(
        entrance = parts.firstOrNull { it.contains("орц") }?.digitsOnly()
            ?: digitParts.getOrNull(0).orEmpty(),
        floor = parts.firstOrNull { it.contains("давхар") }?.digitsOnly()
            ?: digitParts.getOrNull(1).orEmpty(),
        unit = parts.firstOrNull { it.contains("тоот") }?.digitsOnly()
            ?: digitParts.getOrNull(2).orEmpty()
    )
}

private fun composeCheckoutApartment(
    entrance: String,
    floor: String,
    unit: String
): String {
    return listOf(
        entrance.trim().takeIf { it.isNotEmpty() }?.let { "$it-р орц" },
        floor.trim().takeIf { it.isNotEmpty() }?.let { "$it давхар" },
        unit.trim().takeIf { it.isNotEmpty() }?.let { "$it тоот" }
    ).filterNotNull().joinToString(", ")
}

private fun String.digitsOnly(): String = filter(Char::isDigit)
