package mn.reflex.feature.profile

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ArrowForwardIos
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.LocationOn
import androidx.compose.material3.Icon
import androidx.compose.material3.HorizontalDivider
import mn.reflex.core.designsystem.component.ReflexScreenScaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mn.reflex.core.designsystem.component.LoadingIndicator
import mn.reflex.core.designsystem.component.ReflexBottomSheet
import mn.reflex.core.designsystem.component.ReflexIconAction
import mn.reflex.core.designsystem.component.ReflexLoadingSpinner
import mn.reflex.core.designsystem.component.ReflexPopupMenu
import mn.reflex.core.designsystem.component.ReflexPopupMenuItem
import mn.reflex.core.designsystem.component.ReflexScreenTopBar
import mn.reflex.core.designsystem.component.ReflexSwitch
import mn.reflex.core.designsystem.theme.ReflexColors
import mn.reflex.core.designsystem.theme.ReflexTheme
import mn.reflex.core.domain.model.Address

@Composable
fun AddressesScreen(
    viewModel: AddressesViewModel,
    onBack: () -> Unit
) {
    val uiState by viewModel.uiState.collectAsState()
    val apartmentParts = remember(uiState.apartment) { parseAddressApartmentParts(uiState.apartment) }
    val isAddressFormValid = uiState.fullName.trim().isNotEmpty() &&
        uiState.phone.isValidAddressPhone() &&
        uiState.districtId != null &&
        uiState.horooId != null &&
        uiState.building.trim().isNotEmpty() &&
        uiState.apartment.hasCompleteAddressApartmentParts()

    ReflexScreenScaffold(
        topBar = {
            ReflexScreenTopBar(
                title = "Хаягууд",
                titleFontSize = 16.sp,
                titleLetterSpacing = 0.sp,
                startContent = {
                    ReflexIconAction(
                        imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                        contentDescription = "Буцах",
                        tint = ReflexColors.TextPrimary,
                        onClick = onBack,
                        modifier = Modifier.align(Alignment.CenterStart)
                    )
                },
                endContent = {
                    ReflexIconAction(
                        imageVector = Icons.Default.Add,
                        contentDescription = "Хаяг нэмэх",
                        tint = ReflexColors.TextPrimary,
                        onClick = viewModel::startAddingAddress,
                        modifier = Modifier.align(Alignment.CenterEnd)
                    )
                }
            )
        }
    ) { padding ->
        if (uiState.isLoading && uiState.addresses.isEmpty() && !uiState.isAddressFormVisible) {
            LoadingIndicator()
            return@ReflexScreenScaffold
        }

        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .background(ReflexColors.BackgroundPrimary)
        ) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(ReflexTheme.spacing.screenPadding)
            ) {
                when {
                    uiState.addresses.isEmpty() -> {
                        EmptyAddressesState(onAddClick = viewModel::startAddingAddress)
                    }

                    else -> {
                        LazyColumn(
                            modifier = Modifier.weight(1f),
                            verticalArrangement = Arrangement.spacedBy(0.dp),
                            contentPadding = PaddingValues(bottom = 110.dp)
                        ) {
                            items(uiState.addresses, key = { it.id }) { address ->
                                SwipeableAddressCard(
                                    address = address,
                                    onEdit = { viewModel.editAddress(address) },
                                    onSetDefault = { viewModel.setDefault(address.id) },
                                    onDelete = { viewModel.deleteAddress(address.id) }
                                )
                                HorizontalDivider(
                                    color = ReflexColors.ReflexLightGray.copy(alpha = 0.45f)
                                )
                            }
                        }
                    }
                }
            }

            if (uiState.isLoading) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(Color.Black.copy(alpha = 0.2f)),
                    contentAlignment = Alignment.Center
                ) {
                    ReflexLoadingSpinner(
                        color = ReflexColors.TextPrimary,
                        spinnerSize = 32.dp
                    )
                }
            }
        }

        if (uiState.isAddressFormVisible) {
            ReflexBottomSheet(
                onDismissRequest = viewModel::cancelAddressForm,
                skipPartiallyExpanded = true
            ) {
                AddressFormSheetContent(
                    uiState = uiState,
                    apartmentParts = apartmentParts,
                    isAddressFormValid = isAddressFormValid,
                    viewModel = viewModel
                )
            }
        }
    }
}

@Composable
private fun AddressFormSheetContent(
    uiState: AddressesUiState,
    apartmentParts: AddressApartmentParts,
    isAddressFormValid: Boolean,
    viewModel: AddressesViewModel
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(horizontal = ReflexTheme.spacing.screenPadding)
            .padding(bottom = ReflexTheme.spacing.lg)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            AddressToolbarAction(onClick = viewModel::cancelAddressForm) {
                Text("Болих", color = ReflexColors.TextSecondary)
            }
            Text(
                if (uiState.editingAddressId != null) "Хаяг засах" else "Хаяг нэмэх",
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
                color = ReflexColors.TextPrimary,
                textAlign = TextAlign.Center,
                modifier = Modifier.weight(1f)
            )
            AddressToolbarAction(
                onClick = viewModel::saveAddress,
                enabled = isAddressFormValid && !uiState.isSaving
            ) {
                if (uiState.isSaving) {
                    ReflexLoadingSpinner(
                        color = ReflexColors.TextPrimary,
                        spinnerSize = 16.dp
                    )
                } else {
                    Text(
                        "Хадгалах",
                        color = if (isAddressFormValid) ReflexColors.TextPrimary else ReflexColors.TextSecondary
                    )
                }
            }
        }

        Spacer(Modifier.height(ReflexTheme.spacing.md))

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(bottom = ReflexTheme.spacing.lg)
        ) {
            AddressSectionLabel("ХҮЛЭЭН АВАГЧ")
            Spacer(Modifier.height(ReflexTheme.spacing.sm))
            AddressTextInput(
                value = uiState.fullName,
                onValueChange = viewModel::updateFullName,
                placeholder = "Нэр",
                modifier = Modifier.fillMaxWidth()
            )
            Spacer(Modifier.height(ReflexTheme.spacing.sm))
            AddressTextInput(
                value = uiState.phone,
                onValueChange = viewModel::updatePhone,
                placeholder = "Утас",
                keyboardType = KeyboardType.Phone,
                modifier = Modifier.fillMaxWidth()
            )
            Spacer(Modifier.height(ReflexTheme.spacing.lg))

            AddressSectionLabel("ХАЯГ")
            Spacer(Modifier.height(ReflexTheme.spacing.sm))

            AddressStaticField(
                title = "Хот",
                value = "Улаанбаатар",
                modifier = Modifier.fillMaxWidth()
            )
            Spacer(Modifier.height(ReflexTheme.spacing.sm))

            if (uiState.isMetadataLoading) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    ReflexLoadingSpinner(
                        color = ReflexColors.TextPrimary,
                        spinnerSize = 18.dp
                    )
                    Spacer(Modifier.width(ReflexTheme.spacing.sm))
                    Text(
                        "Байршлын мэдээлэл ачаалж байна",
                        fontSize = 15.sp,
                        color = ReflexColors.TextSecondary
                    )
                }
                Spacer(Modifier.height(ReflexTheme.spacing.sm))
            }

            var districtExpanded by remember { mutableStateOf(false) }
            Box {
                AddressSelectorCard(
                    title = "Дүүрэг",
                    value = uiState.district,
                    placeholder = "Дүүрэг сонгох",
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                            enabled = uiState.districts.isNotEmpty()
                        ) {
                            districtExpanded = true
                        }
                )
                ReflexPopupMenu(
                    expanded = districtExpanded,
                    onDismissRequest = { districtExpanded = false },
                    modifier = Modifier.fillMaxWidth()
                ) {
                    uiState.districts.forEach { district ->
                        ReflexPopupMenuItem(
                            text = district.name,
                            onClick = {
                                viewModel.updateDistrict(district)
                                districtExpanded = false
                            }
                        )
                    }
                }
            }
            Spacer(Modifier.height(ReflexTheme.spacing.sm))

            var horooExpanded by remember { mutableStateOf(false) }
            Box {
                AddressSelectorCard(
                    title = "Хороо",
                    value = uiState.khoroo,
                    placeholder = "Хороо сонгох",
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                            enabled = uiState.districtId != null && uiState.availableHoroos.isNotEmpty()
                        ) {
                            horooExpanded = true
                        },
                    enabled = uiState.districtId != null
                )
                ReflexPopupMenu(
                    expanded = horooExpanded,
                    onDismissRequest = { horooExpanded = false },
                    modifier = Modifier.fillMaxWidth()
                ) {
                    uiState.availableHoroos.forEach { horoo ->
                        ReflexPopupMenuItem(
                            text = horoo.name,
                            onClick = {
                                viewModel.updateKhoroo(horoo)
                                horooExpanded = false
                            }
                        )
                    }
                }
            }
            Spacer(Modifier.height(ReflexTheme.spacing.sm))
            AddressTextInput(
                value = uiState.building,
                onValueChange = viewModel::updateBuilding,
                placeholder = "Байр, гудамж",
                modifier = Modifier.fillMaxWidth()
            )
            Spacer(Modifier.height(ReflexTheme.spacing.sm))

            Row(horizontalArrangement = Arrangement.spacedBy(ReflexTheme.spacing.sm)) {
                AddressTextInput(
                    value = apartmentParts.entrance,
                    onValueChange = {
                        viewModel.updateApartment(
                            composeAddressApartment(
                                entrance = it,
                                floor = apartmentParts.floor,
                                unit = apartmentParts.unit
                            )
                        )
                    },
                    placeholder = "Орц",
                    keyboardType = KeyboardType.Number,
                    modifier = Modifier.weight(1f)
                )
                AddressTextInput(
                    value = apartmentParts.floor,
                    onValueChange = {
                        viewModel.updateApartment(
                            composeAddressApartment(
                                entrance = apartmentParts.entrance,
                                floor = it,
                                unit = apartmentParts.unit
                            )
                        )
                    },
                    placeholder = "Давхар",
                    keyboardType = KeyboardType.Number,
                    modifier = Modifier.weight(1f)
                )
                AddressTextInput(
                    value = apartmentParts.unit,
                    onValueChange = {
                        viewModel.updateApartment(
                            composeAddressApartment(
                                entrance = apartmentParts.entrance,
                                floor = apartmentParts.floor,
                                unit = it
                            )
                        )
                    },
                    placeholder = "Тоот",
                    keyboardType = KeyboardType.Number,
                    modifier = Modifier.weight(1f)
                )
            }

            Spacer(Modifier.height(ReflexTheme.spacing.sm))
            DefaultAddressToggle(
                checked = uiState.isDefault,
                onCheckedChange = viewModel::updateIsDefault
            )

            if (uiState.error != null) {
                Spacer(Modifier.height(ReflexTheme.spacing.sm))
                Text(uiState.error, color = ReflexColors.TextSecondary)
            }
        }
    }
}

@Composable
private fun EmptyAddressesState(onAddClick: () -> Unit) {
    Column(
        modifier = Modifier.fillMaxSize(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        Icon(
            Icons.Outlined.LocationOn,
            contentDescription = null,
            tint = ReflexColors.ReflexGray,
            modifier = Modifier.size(48.dp)
        )
        Spacer(Modifier.height(ReflexTheme.spacing.md))
        Text(
            "Хаяг байхгүй",
            fontSize = 16.sp,
            fontWeight = FontWeight.Medium,
            color = ReflexColors.TextPrimary
        )
        Text(
            "Хүргэлтийн хаягаа нэмнэ үү",
            fontSize = 14.sp,
            color = ReflexColors.TextSecondary,
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(top = ReflexTheme.spacing.xs)
        )
        Spacer(Modifier.height(ReflexTheme.spacing.lg))
        val interactionSource = remember { MutableInteractionSource() }
        Box(
            modifier = Modifier
                .clip(RoundedCornerShape(ReflexTheme.cornerRadius.pill))
                .background(ReflexColors.TextPrimary)
                .clickable(
                    interactionSource = interactionSource,
                    indication = null,
                    onClick = onAddClick
                )
                .padding(horizontal = ReflexTheme.spacing.lg, vertical = ReflexTheme.spacing.sm),
            contentAlignment = Alignment.Center
        ) {
            Text(
                "ХАЯГ НЭМЭХ",
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold,
                letterSpacing = 1.sp,
                color = ReflexColors.ReflexWhite
            )
        }
    }
}

@Composable
private fun SwipeableAddressCard(
    address: Address,
    onEdit: () -> Unit,
    onSetDefault: () -> Unit,
    onDelete: () -> Unit
) {
    val density = LocalDensity.current
    val trailingActionWidthPx = with(density) { 160.dp.toPx() }
    val leadingActionWidthPx = with(density) { 96.dp.toPx() }
    val commitThresholdPx = with(density) { 72.dp.toPx() }
    var offsetX by remember(address.id) { mutableFloatStateOf(0f) }
    var isDragging by remember(address.id) { mutableStateOf(false) }
    val animatedOffsetX by animateFloatAsState(
        targetValue = offsetX,
        animationSpec = tween(durationMillis = if (isDragging) 0 else 180),
        label = "addressSwipeOffset"
    )

    fun closeActions() {
        offsetX = 0f
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
    ) {
        AddressSwipeActions(
            address = address,
            onSetDefault = {
                closeActions()
                onSetDefault()
            },
            onEdit = {
                closeActions()
                onEdit()
            },
            onDelete = {
                closeActions()
                onDelete()
            }
        )

        Box(
            modifier = Modifier
                .graphicsLayer { translationX = animatedOffsetX }
                .background(ReflexColors.BackgroundPrimary)
                .pointerInput(address.id, address.isDefault) {
                    detectHorizontalDragGestures(
                        onDragStart = { isDragging = true },
                        onHorizontalDrag = { change, dragAmount ->
                            change.consume()
                            val minOffset = -trailingActionWidthPx
                            val maxOffset = if (address.isDefault) 0f else leadingActionWidthPx
                            offsetX = (offsetX + dragAmount).coerceIn(minOffset, maxOffset)
                        },
                        onDragEnd = {
                            isDragging = false
                            offsetX = when {
                                offsetX >= commitThresholdPx && !address.isDefault -> {
                                    onSetDefault()
                                    0f
                                }
                                offsetX <= -commitThresholdPx -> -trailingActionWidthPx
                                else -> 0f
                            }
                        },
                        onDragCancel = {
                            isDragging = false
                            closeActions()
                        }
                    )
                }
        ) {
            AddressCard(address = address, onEdit = onEdit)
        }
    }
}

@Composable
private fun AddressSwipeActions(
    address: Address,
    onSetDefault: () -> Unit,
    onEdit: () -> Unit,
    onDelete: () -> Unit
) {
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(ReflexColors.BackgroundSecondary)
    ) {
        if (!address.isDefault) {
            AddressSwipeActionButton(
                text = "Үндсэн",
                icon = Icons.Default.Star,
                backgroundColor = ReflexColors.Warning,
                onClick = onSetDefault,
                modifier = Modifier.align(Alignment.CenterStart)
            )
        }

        Row(
            modifier = Modifier.align(Alignment.CenterEnd),
            verticalAlignment = Alignment.CenterVertically
        ) {
            AddressSwipeActionButton(
                text = "Засах",
                icon = Icons.Default.Edit,
                backgroundColor = ReflexColors.TextSecondary,
                onClick = onEdit
            )
            AddressSwipeActionButton(
                text = "Устгах",
                icon = Icons.Default.Delete,
                // Destructive actions are gray, not red (red = signal states only).
                backgroundColor = ReflexColors.Hairline,
                onClick = onDelete
            )
        }
    }
}

@Composable
private fun AddressSwipeActionButton(
    text: String,
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    backgroundColor: androidx.compose.ui.graphics.Color,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val interactionSource = remember { MutableInteractionSource() }

    Box(
        modifier = modifier
            .width(80.dp)
            .fillMaxSize()
            .background(backgroundColor)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            ),
        contentAlignment = Alignment.Center
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = Color.White,
                modifier = Modifier.size(18.dp)
            )
            Spacer(Modifier.height(4.dp))
            Text(
                text = text,
                color = Color.White,
                fontSize = 11.sp,
                fontWeight = FontWeight.Medium
            )
        }
    }
}

@Composable
private fun AddressToolbarAction(
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    onClick: () -> Unit,
    content: @Composable () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }

    Box(
        modifier = modifier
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
private fun AddressCard(
    address: Address,
    onEdit: () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onEdit
            )
            .padding(vertical = ReflexTheme.spacing.xs)
    ) {
        Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
            Column(modifier = Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        address.fullName.ifBlank { "Хүргэлтийн хаяг" },
                        fontSize = 15.sp,
                        fontWeight = FontWeight.Medium,
                        color = ReflexColors.TextPrimary
                    )
                    Spacer(Modifier.width(ReflexTheme.spacing.sm))
                    if (address.isDefault) {
                        Text(
                            "Үндсэн",
                            color = ReflexColors.ReflexWhite,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.SemiBold,
                            modifier = Modifier
                                .clip(RoundedCornerShape(50))
                                .background(ReflexColors.TextPrimary)
                                .padding(horizontal = 6.dp, vertical = 2.dp)
                        )
                    }
                }
                Spacer(Modifier.height(ReflexTheme.spacing.xxs))
                Text(text = address.fullAddress, fontSize = 14.sp, color = ReflexColors.TextSecondary, lineHeight = 20.sp)
                address.phone?.takeIf { it.isNotBlank() }?.let {
                    Spacer(Modifier.height(ReflexTheme.spacing.xxs))
                    Text(it, fontSize = 14.sp, color = ReflexColors.TextSecondary)
                }
            }
            Icon(
                Icons.AutoMirrored.Filled.ArrowForwardIos,
                contentDescription = null,
                tint = ReflexColors.ReflexGray,
                modifier = Modifier.size(14.dp)
            )
        }
    }
}

@Composable
private fun DefaultAddressToggle(
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .background(ReflexColors.BackgroundSecondary)
            .padding(horizontal = ReflexTheme.spacing.md, vertical = ReflexTheme.spacing.sm),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            "Үндсэн хаяг болгох",
            fontSize = 15.sp,
            color = ReflexColors.TextPrimary
        )
        ReflexSwitch(
            checked = checked,
            onCheckedChange = onCheckedChange
        )
    }
}

@Composable
private fun AddressSectionLabel(text: String) {
    Text(
        text,
        fontSize = 12.sp,
        fontWeight = FontWeight.Medium,
        letterSpacing = 2.sp,
        color = ReflexColors.TextSecondary
    )
}

@Composable
private fun AddressStaticField(
    title: String,
    value: String,
    modifier: Modifier = Modifier
) {
    AddressFieldCard(modifier = modifier) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                title,
                fontSize = 15.sp,
                color = ReflexColors.TextPrimary,
                modifier = Modifier.weight(1f)
            )
            Text(
                value,
                fontSize = 15.sp,
                color = ReflexColors.TextPrimary
            )
        }
    }
}

@Composable
private fun AddressSelectorCard(
    title: String,
    value: String,
    placeholder: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true
) {
    AddressFieldCard(modifier = modifier) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                title,
                fontSize = 15.sp,
                color = ReflexColors.TextPrimary,
                modifier = Modifier.weight(1f)
            )
            Text(
                text = value.ifBlank { placeholder },
                fontSize = 15.sp,
                color = if (value.isBlank() || !enabled) ReflexColors.TextSecondary else ReflexColors.TextPrimary,
                textAlign = TextAlign.End,
                modifier = Modifier.weight(1f)
            )
            Spacer(Modifier.width(ReflexTheme.spacing.xs))
            Icon(
                imageVector = Icons.Default.KeyboardArrowDown,
                contentDescription = null,
                tint = if (enabled) ReflexColors.TextSecondary else ReflexColors.ReflexGray,
                modifier = Modifier.size(20.dp)
            )
        }
    }
}

@Composable
private fun AddressTextInput(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    keyboardType: KeyboardType = KeyboardType.Text,
    modifier: Modifier = Modifier
) {
    AddressFieldCard(modifier = modifier) {
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            modifier = Modifier.fillMaxWidth(),
            textStyle = androidx.compose.ui.text.TextStyle(color = ReflexColors.TextPrimary, fontSize = 15.sp),
            keyboardOptions = KeyboardOptions(keyboardType = keyboardType),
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
private fun AddressFieldCard(
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit
) {
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(ReflexTheme.cornerRadius.medium))
            .background(ReflexColors.BackgroundSecondary)
            .padding(horizontal = ReflexTheme.spacing.md, vertical = ReflexTheme.spacing.sm),
        content = content
    )
}

private data class AddressApartmentParts(
    val entrance: String = "",
    val floor: String = "",
    val unit: String = ""
)

private fun parseAddressApartmentParts(value: String): AddressApartmentParts {
    val parts = value.split(",").map { it.trim() }
    return AddressApartmentParts(
        entrance = parts.firstOrNull { it.contains("орц") }?.digitsOnly().orEmpty(),
        floor = parts.firstOrNull { it.contains("давхар") }?.digitsOnly().orEmpty(),
        unit = parts.firstOrNull { it.contains("тоот") }?.digitsOnly().orEmpty()
    )
}

private fun composeAddressApartment(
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

private fun String.hasCompleteAddressApartmentParts(): Boolean {
    return split(",")
        .map { it.trim() }
        .filter { it.isNotBlank() }
        .size >= 3
}

private fun String.isValidAddressPhone(): Boolean = length == 8 && all(Char::isDigit)

private fun String.digitsOnly(): String = filter(Char::isDigit)
