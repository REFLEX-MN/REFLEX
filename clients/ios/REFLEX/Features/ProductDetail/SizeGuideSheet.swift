import SwiftUI
import REFLEXCore

enum ProductSizeGuideKind {
    case apparel
    case shoes
}

// MARK: - Size Guide Sheet
struct SizeGuideSheet: View {
    @Environment(\.dismiss) private var dismiss

    let product: Product
    let guideKind: ProductSizeGuideKind

    private var relevantSizes: [ProductSize] {
        let familySizes = product.sizes.filter { size in
            switch guideKind {
            case .apparel:
                return size.isApparelSize
            case .shoes:
                return size.isShoeSize
            }
        }
        return ProductSize.sortedByDisplayOrder(familySizes)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.lg) {
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Text(guideKind == .shoes ? "Гутлын хэмжээг хэрхэн сонгох вэ?" : "Хэрхэн хэмжих вэ?")
                            .font(.reflexDisplay(20, weight: .bold))
                            .foregroundColor(.textPrimary)

                        Text(guideKind == .shoes
                             ? "Хөлийн уртаа хэмжиж доорх хүснэгттэй харьцуулан тохирох дугаарыг сонгоно уу."
                             : "Өөрийн биеийн хэмжээг зөв хэмжиж, хүснэгттэй харьцуулна уу.")
                            .font(.reflexBody(14))
                            .foregroundColor(.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Spacing.screenPadding)

                    if guideKind == .shoes {
                        ShoeMeasurementInstructions()
                            .padding(.horizontal, Spacing.screenPadding)
                    } else {
                        ApparelMeasurementInstructions()
                            .padding(.horizontal, Spacing.screenPadding)
                    }

                    Divider()
                        .padding(.horizontal, Spacing.screenPadding)

                    if guideKind == .shoes {
                        ShoeSizeChartTable(sizes: relevantSizes)
                            .padding(.horizontal, Spacing.screenPadding)
                    } else {
                        ApparelSizeChartTable(sizes: relevantSizes)
                            .padding(.horizontal, Spacing.screenPadding)
                    }

                    SizeGuideTips(guideKind: guideKind)
                        .padding(.horizontal, Spacing.screenPadding)
                }
                .padding(.vertical, Spacing.lg)
            }
            .navigationTitle(guideKind == .shoes ? "Гутлын хэмжээ" : "Хэмжээний хүснэгт")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Хаах") {
                        dismiss()
                    }
                    .foregroundColor(.textPrimary)
                }
            }
        }
    }
}

// MARK: - Apparel Instructions
private struct ApparelMeasurementInstructions: View {
    var body: some View {
        VStack(spacing: Spacing.md) {
            MeasurementRow(
                icon: "ruler",
                title: "Цээж",
                description: "Цээжний хамгийн өргөн хэсгээр хэмжинэ"
            )

            MeasurementRow(
                icon: "ruler",
                title: "Бэл",
                description: "Бэлний хамгийн нарийн хэсгээр хэмжинэ"
            )

            MeasurementRow(
                icon: "ruler",
                title: "Ташаа",
                description: "Ташааны хамгийн өргөн хэсгээр хэмжинэ"
            )
        }
    }
}

// MARK: - Shoe Instructions
private struct ShoeMeasurementInstructions: View {
    var body: some View {
        VStack(spacing: Spacing.md) {
            MeasurementRow(
                icon: "shoeprints.fill",
                title: "Хөлөө тэгш тавих",
                description: "Зогсоо байрлалд цаасан дээр хөлөө бүтнээр нь тавина"
            )

            MeasurementRow(
                icon: "pencil.line",
                title: "Уртыг тэмдэглэх",
                description: "Өсгийн ар болон хамгийн урт хурууны үзүүрийг тэмдэглэнэ"
            )

            MeasurementRow(
                icon: "ruler",
                title: "См-ээр хэмжих",
                description: "Хоёр тэмдэгтийн хоорондох зайг хэмжээд хүснэгттэй тулгана"
            )
        }
    }
}

// MARK: - Shared Row
private struct MeasurementRow: View {
    let icon: String
    let title: String
    let description: String

    var body: some View {
        HStack(spacing: Spacing.md) {
            ZStack {
                Circle()
                    .fill(Color.backgroundSecondary)
                    .frame(width: 44, height: 44)

                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundColor(.textPrimary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.reflexBody(15, weight: .semibold))
                    .foregroundColor(.textPrimary)

                Text(description)
                    .font(.reflexBody(13))
                    .foregroundColor(.textSecondary)
            }

            Spacer()
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Apparel Table
private struct ApparelSizeChartTable: View {
    let sizes: [ProductSize]

    private let allRows: [ApparelSizeRow] = [
        .init(size: .xs, chest: "82-86", waist: "62-66", hip: "86-90"),
        .init(size: .s, chest: "86-90", waist: "66-70", hip: "90-94"),
        .init(size: .m, chest: "90-94", waist: "70-74", hip: "94-98"),
        .init(size: .l, chest: "94-98", waist: "74-78", hip: "98-102"),
        .init(size: .xl, chest: "98-102", waist: "78-82", hip: "102-106"),
        .init(size: .xxl, chest: "102-108", waist: "82-88", hip: "106-112"),
        .init(size: .xxxl, chest: "108-114", waist: "88-94", hip: "112-118"),
        .init(size: .xxxxl, chest: "114-120", waist: "94-100", hip: "118-124")
    ]

    private var rows: [ApparelSizeRow] {
        guard !sizes.isEmpty else { return allRows }
        let allowed = Set(sizes)
        return allRows.filter { allowed.contains($0.size) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                SizeChartCell(text: "Хэмжээ", isHeader: true)
                SizeChartCell(text: "Цээж (см)", isHeader: true)
                SizeChartCell(text: "Бэл (см)", isHeader: true)
                SizeChartCell(text: "Ташаа (см)", isHeader: true)
            }
            .background(Color.reflexLightGray)

            ForEach(rows, id: \.size) { row in
                HStack(spacing: 0) {
                    SizeChartCell(text: row.size.rawValue, isSizeColumn: true)
                    SizeChartCell(text: row.chest)
                    SizeChartCell(text: row.waist)
                    SizeChartCell(text: row.hip)
                }
                .background(Color.surface)

                Divider()
            }
        }
        // Locked v2: sharp corners, 1pt hairline frame.
        .overlay(
            Rectangle()
                .stroke(Color.reflexLightGray, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Хувцасны хэмжээний хүснэгт")
    }
}

private struct ApparelSizeRow {
    let size: ProductSize
    let chest: String
    let waist: String
    let hip: String
}

// MARK: - Shoe Table
private struct ShoeSizeChartTable: View {
    let sizes: [ProductSize]

    private let allRows: [ShoeSizeRow] = [
        .init(size: .size35, footLength: "22.5", usWomen: "5"),
        .init(size: .size36, footLength: "23.0", usWomen: "5.5"),
        .init(size: .size37, footLength: "23.5", usWomen: "6.5"),
        .init(size: .size38, footLength: "24.0", usWomen: "7"),
        .init(size: .size39, footLength: "24.5", usWomen: "8"),
        .init(size: .size40, footLength: "25.0", usWomen: "8.5"),
        .init(size: .size41, footLength: "25.5", usWomen: "9.5"),
        .init(size: .size42, footLength: "26.0", usWomen: "10"),
        .init(size: .size43, footLength: "26.5", usWomen: "11"),
        .init(size: .size44, footLength: "27.0", usWomen: "11.5"),
        .init(size: .size45, footLength: "27.5", usWomen: "12.5"),
        .init(size: .size46, footLength: "28.0", usWomen: "13")
    ]

    private var rows: [ShoeSizeRow] {
        guard !sizes.isEmpty else { return allRows }
        let allowed = Set(sizes)
        return allRows.filter { allowed.contains($0.size) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                SizeChartCell(text: "EU", isHeader: true)
                SizeChartCell(text: "Хөлийн урт (см)", isHeader: true)
                SizeChartCell(text: "US эмэгтэй", isHeader: true)
            }
            .background(Color.reflexLightGray)

            ForEach(rows, id: \.size) { row in
                HStack(spacing: 0) {
                    SizeChartCell(text: row.size.rawValue, isSizeColumn: true)
                    SizeChartCell(text: row.footLength)
                    SizeChartCell(text: row.usWomen)
                }
                .background(Color.surface)

                Divider()
            }
        }
        // Locked v2: sharp corners, 1pt hairline frame.
        .overlay(
            Rectangle()
                .stroke(Color.reflexLightGray, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Гутлын хэмжээний хүснэгт")
    }
}

private struct ShoeSizeRow {
    let size: ProductSize
    let footLength: String
    let usWomen: String
}

// MARK: - Shared Table Cell
private struct SizeChartCell: View {
    let text: String
    var isHeader: Bool = false
    var isSizeColumn: Bool = false

    var body: some View {
        Text(text)
            .font(.reflexBody(isHeader ? 12 : 14, weight: isHeader || isSizeColumn ? .semibold : .regular))
            .foregroundColor(isHeader ? .textSecondary : .textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.sm)
            .background(isSizeColumn ? Color.backgroundSecondary.opacity(0.5) : Color.clear)
    }
}

// MARK: - Tips
private struct SizeGuideTips: View {
    let guideKind: ProductSizeGuideKind

    private var tips: [String] {
        switch guideKind {
        case .apparel:
            return [
                "Хоёр хэмжээний завсар байвал сул өмсөх бол том хэмжээг сонгоно уу",
                "Материалын суналт, эсгүүрээс шалтгаалан бага зэрэг зөрүү гарч болно",
                "Загвар бүрийн available size зөвхөн тухайн бүтээгдэхүүн дээр харагдана"
            ]
        case .shoes:
            return [
                "Өдрийн төгсгөлд хэмжвэл хөлийн бодит хэмжээнд илүү ойр байдаг",
                "Зузаан оймстой өмсөх бол 0.5 см илүү зайтай хэмжээг сонгоно уу",
                "Тухайн загварт зөвхөн бүтээгдэхүүн дээр харагдаж буй size-ууд зарагдана"
            ]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("Зөвлөмж")
                .font(.reflexDisplay(18, weight: .bold))
                .foregroundColor(.textPrimary)

            VStack(alignment: .leading, spacing: Spacing.sm) {
                ForEach(tips, id: \.self) { tip in
                    TipRow(text: tip)
                }
            }
        }
        // Flat on the sheet background (locked v2: no rounded card chrome).
    }
}

private struct TipRow: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.sm) {
            // Monochrome (locked palette: no green accents)
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16))
                .foregroundColor(.textSecondary)

            Text(text)
                .font(.reflexBody(14))
                .foregroundColor(.textSecondary)
        }
    }
}

// MARK: - Size Guide Button
struct SizeGuideButton: View {
    let product: Product
    let guideKind: ProductSizeGuideKind

    @State private var showSizeGuide = false

    var body: some View {
        Button {
            showSizeGuide = true
            AnalyticsService.trackSizeGuideViewed(productId: product.sourceId)
        } label: {
            HStack(spacing: Spacing.xxs) {
                Image(systemName: "ruler")
                    .font(.system(size: 12))
                Text(guideKind == .shoes ? "Гутлын хэмжээ" : "Хэмжээний хүснэгт")
                    .font(.reflexBody(13, weight: .medium))
            }
            .foregroundColor(.textSecondary)
        }
        .sheet(isPresented: $showSizeGuide) {
            SizeGuideSheet(product: product, guideKind: guideKind)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .accessibilityLabel(guideKind == .shoes ? "Гутлын хэмжээний заавар үзэх" : "Хэмжээний хүснэгт үзэх")
    }
}

#Preview {
    SizeGuideSheet(product: Product.samples[0], guideKind: .apparel)
}
