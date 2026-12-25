import SwiftUI
import REFLEXCore

// MARK: - Filters Sheet
struct FiltersSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedSizes: Set<ProductSize>
    @Binding var sortOption: SortOption
    @Binding var minPrice: Double
    @Binding var maxPrice: Double
    @Binding var priceFilterActive: Bool
    let availableSizes: [ProductSize]
    let searching: Bool

    private var hasActiveFilters: Bool {
        !selectedSizes.isEmpty || sortOption != .newest || priceFilterActive
    }

    var body: some View {
        NavigationStack {
            List {
                // Sort Section
                Section {
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Text("ЭРЭМБЭЛЭХ")
                            .font(.reflexBody(12, weight: .medium))
                            .foregroundColor(.textSecondary)
                            .tracking(1)

                        HStack(spacing: Spacing.xs) {
                            ForEach(SortOption.allCases, id: \.self) { option in
                                SortOptionButton(
                                    label: searching && option == .newest ? "Хамаарлаар" : option.rawValue,
                                    isSelected: sortOption == option
                                ) {
                                    withAnimation(.reflexQuick) {
                                        sortOption = option
                                    }
                                }
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: Spacing.md, leading: Spacing.md, bottom: Spacing.md, trailing: Spacing.md))
                }

                // Price Range Section
                Section {
                    VStack(alignment: .leading, spacing: Spacing.md) {
                        HStack {
                            Text("ҮНИЙН ХҮРЭЭ")
                                .font(.reflexBody(12, weight: .medium))
                                .foregroundColor(.textSecondary)
                                .tracking(1)

                            Spacer()

                            Toggle("", isOn: $priceFilterActive)
                                .labelsHidden()
                                .tint(.accent)
                                .accessibilityLabel("Үнийн хүрээгээр шүүх")
                        }

                        if priceFilterActive {
                            VStack(spacing: Spacing.sm) {
                                HStack {
                                    Text("₮\(Int(minPrice).formatted())")
                                        .font(.reflexBody(13, weight: .medium))
                                        .foregroundColor(.textPrimary)
                                    Spacer()
                                    Text("₮\(Int(maxPrice).formatted())")
                                        .font(.reflexBody(13, weight: .medium))
                                        .foregroundColor(.textPrimary)
                                }

                                PriceRangeSlider(
                                    minValue: $minPrice,
                                    maxValue: $maxPrice,
                                    range: 0...500000
                                )
                            }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .listRowInsets(EdgeInsets(top: Spacing.md, leading: Spacing.md, bottom: Spacing.md, trailing: Spacing.md))
                    .animation(.reflexQuick, value: priceFilterActive)
                }

                // Size Section
                Section {
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Text("ХЭМЖЭЭ")
                            .font(.reflexBody(12, weight: .medium))
                            .foregroundColor(.textSecondary)
                            .tracking(1)

                        if availableSizes.isEmpty {
                            Text("Энэ ангилалд сонгох хэмжээ алга байна")
                                .font(.reflexBody(13))
                                .foregroundColor(.textSecondary)
                        } else {
                            LazyVGrid(columns: [
                                GridItem(.flexible()),
                                GridItem(.flexible()),
                                GridItem(.flexible())
                            ], spacing: Spacing.sm) {
                                ForEach(availableSizes, id: \.self) { size in
                                    SizeFilterButton(
                                        size: size,
                                        isSelected: selectedSizes.contains(size)
                                    ) {
                                        if selectedSizes.contains(size) {
                                            selectedSizes.remove(size)
                                        } else {
                                            selectedSizes.insert(size)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: Spacing.md, leading: Spacing.md, bottom: Spacing.md, trailing: Spacing.md))
                }

                // Clear All Button
                if hasActiveFilters {
                    Section {
                        Button {
                            withAnimation(.reflexQuick) {
                                selectedSizes.removeAll()
                                sortOption = .newest
                                priceFilterActive = false
                                minPrice = 0
                                maxPrice = 500000
                            }
                        } label: {
                            HStack {
                                Image(systemName: "xmark.circle")
                                Text("Бүгдийг цэвэрлэх")
                            }
                            .foregroundColor(.destructive)
                            .frame(maxWidth: .infinity)
                        }
                        .accessibilityHint("Бүх шүүлтүүрийг цэвэрлэх")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Шүүлтүүр")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Хаах") {
                        dismiss()
                    }
                    .foregroundColor(.textSecondary)
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Хэрэглэх") {
                        // Analytics: track filter applied
                        AnalyticsService.trackFilterApplied(
                            sizes: selectedSizes.map { $0.rawValue },
                            sortOption: sortOption.rawValue,
                            priceRange: priceFilterActive ? (min: minPrice, max: maxPrice) : nil,
                            categoryId: nil
                        )
                        dismiss()
                    }
                    .foregroundColor(.accent)
                    .fontWeight(.semibold)
                }
            }
        }
    }
}

// MARK: - Sort Option Button
struct SortOptionButton: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.reflexBody(12, weight: isSelected ? .semibold : .regular))
                .foregroundColor(isSelected ? .onAccent : .textPrimary)
                .padding(.horizontal, Spacing.sm)
                .padding(.vertical, Spacing.xs)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.small)
                        .fill(isSelected ? Color.accent : Color.backgroundSecondary)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

// MARK: - Size Filter Button
struct SizeFilterButton: View {
    let size: ProductSize
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(size.rawValue)
                .font(.reflexBody(13, weight: isSelected ? .semibold : .regular))
                .foregroundColor(isSelected ? .onAccent : .textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Spacing.sm)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.small)
                        .fill(isSelected ? Color.accent : Color.backgroundSecondary)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Хэмжээ \(size.rawValue)")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

// MARK: - Price Range Slider
struct PriceRangeSlider: View {
    @Binding var minValue: Double
    @Binding var maxValue: Double
    let range: ClosedRange<Double>

    private let thumbSize: CGFloat = 24
    private let trackHeight: CGFloat = 4

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width - thumbSize

            ZStack(alignment: .leading) {
                // Background track
                RoundedRectangle(cornerRadius: trackHeight / 2)
                    .fill(Color.backgroundSecondary)
                    .frame(height: trackHeight)

                // Active track
                RoundedRectangle(cornerRadius: trackHeight / 2)
                    .fill(Color.accent)
                    .frame(
                        width: CGFloat((maxValue - minValue) / (range.upperBound - range.lowerBound)) * width,
                        height: trackHeight
                    )
                    .offset(x: CGFloat((minValue - range.lowerBound) / (range.upperBound - range.lowerBound)) * width + thumbSize / 2)

                // Min thumb
                Circle()
                    .fill(Color.accent)
                    .frame(width: thumbSize, height: thumbSize)
                    .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                    .offset(x: CGFloat((minValue - range.lowerBound) / (range.upperBound - range.lowerBound)) * width)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                let newValue = range.lowerBound + Double(value.location.x / width) * (range.upperBound - range.lowerBound)
                                minValue = min(max(range.lowerBound, newValue), maxValue - 10000)
                            }
                    )
                    .accessibilityLabel("Хамгийн бага үнэ")
                    .accessibilityValue("₮\(Int(minValue).formatted())")

                // Max thumb
                Circle()
                    .fill(Color.accent)
                    .frame(width: thumbSize, height: thumbSize)
                    .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                    .offset(x: CGFloat((maxValue - range.lowerBound) / (range.upperBound - range.lowerBound)) * width)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                let newValue = range.lowerBound + Double(value.location.x / width) * (range.upperBound - range.lowerBound)
                                maxValue = max(min(range.upperBound, newValue), minValue + 10000)
                            }
                    )
                    .accessibilityLabel("Хамгийн их үнэ")
                    .accessibilityValue("₮\(Int(maxValue).formatted())")
            }
        }
        .frame(height: thumbSize)
    }
}
