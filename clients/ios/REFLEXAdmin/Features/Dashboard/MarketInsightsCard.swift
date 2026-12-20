import SwiftUI
import REFLEXCore

/// "Зах зээлийн байдал" card: the store's own week-over-week pulse, live MNT
/// exchange rates, and IMF macro indicators for Mongolia. Sections appear
/// only when their data source responded.
struct MarketInsightsCard: View {
    let insights: AdminMarketInsights

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("ЗАХ ЗЭЭЛИЙН БАЙДАЛ")
                .font(.reflexBody(12, weight: .medium))
                .foregroundColor(.adminTextSecondary)
                .tracking(2)

            StoreTrendSection(trend: insights.storeTrend)

            if !insights.exchangeRates.isEmpty {
                ExchangeRatesSection(
                    rates: insights.exchangeRates,
                    source: insights.ratesSource
                )
            }

            if !insights.macro.isEmpty {
                MacroSection(
                    indicators: insights.macro,
                    source: insights.macroSource
                )
            }
        }
        .padding(Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .fill(Color.adminSurface)
        )
    }
}

// MARK: - Store trend

private struct StoreTrendSection: View {
    let trend: AdminStoreTrend

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            AdminSectionLabel(title: "МАНАЙ ДЭЛГҮҮР — СҮҮЛИЙН \(trend.windowDays) ХОНОГ")

            TrendRow(
                title: "Орлого",
                value: trend.currentRevenue.compactTugrik,
                current: trend.currentRevenue,
                previous: trend.previousRevenue
            )
            TrendRow(
                title: "Захиалга",
                value: "\(trend.currentOrders)",
                current: Double(trend.currentOrders),
                previous: Double(trend.previousOrders)
            )
            TrendRow(
                title: "Дундаж сагс",
                value: trend.currentAverageOrderValue.compactTugrik,
                current: trend.currentAverageOrderValue,
                previous: trend.previousAverageOrderValue
            )

            Text("Өмнөх \(trend.windowDays) хоногтой харьцуулав")
                .font(.reflexBody(11))
                .foregroundColor(.adminTextSecondary)
        }
    }
}

private struct TrendRow: View {
    let title: String
    let value: String
    let current: Double
    let previous: Double

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Text(title)
                .font(.reflexBody(13))
                .foregroundColor(.adminTextSecondary)

            Spacer()

            Text(value)
                .font(.reflexBody(14, weight: .semibold))
                .foregroundColor(.adminTextPrimary)

            changeBadge
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var changeBadge: some View {
        if previous > 0 {
            let change = (current - previous) / previous * 100
            let rising = change >= 0
            HStack(spacing: 2) {
                Image(systemName: rising ? "arrow.up.right" : "arrow.down.right")
                    .font(.system(size: 9, weight: .bold))
                Text(String(format: "%+.0f%%", change))
                    .font(.reflexBody(11, weight: .semibold))
            }
            .foregroundColor(rising ? .adminSuccess : .adminRed)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill((rising ? Color.adminSuccess : Color.adminRed).opacity(0.12))
            )
        } else if current > 0 {
            Text("шинэ")
                .font(.reflexBody(11, weight: .medium))
                .foregroundColor(.adminTextSecondary)
        }
    }
}

// MARK: - Exchange rates

private struct ExchangeRatesSection: View {
    let rates: [AdminExchangeRate]
    let source: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            AdminSectionLabel(title: "ВАЛЮТЫН ХАНШ")

            ForEach(rates) { rate in
                HStack(spacing: Spacing.sm) {
                    Text(currencyLabel(rate.currency))
                        .font(.reflexBody(13))
                        .foregroundColor(.adminTextSecondary)

                    Spacer()

                    if let buy = rate.buyRate, let sell = rate.sellRate {
                        Text("\(rateText(buy)) / \(rateText(sell))")
                            .font(.reflexBody(11))
                            .foregroundColor(.adminTextSecondary)
                    }

                    Text("\(rateText(rate.midRate))₮")
                        .font(.reflexBody(14, weight: .semibold))
                        .foregroundColor(.adminTextPrimary)
                }
                .padding(.vertical, 2)
            }

            if let source {
                Text("Эх сурвалж: \(source)")
                    .font(.reflexBody(11))
                    .foregroundColor(.adminTextSecondary)
            }
        }
    }

    private func currencyLabel(_ code: String) -> String {
        switch code {
        case "USD": return "🇺🇸 Ам.доллар"
        case "CNY": return "🇨🇳 Юань"
        case "KRW": return "🇰🇷 Вон"
        case "EUR": return "🇪🇺 Евро"
        default: return code
        }
    }

    private static let wholeRateFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    private func rateText(_ value: Double) -> String {
        if value >= 100 {
            return Self.wholeRateFormatter.string(from: NSNumber(value: value)) ?? String(format: "%.0f", value)
        }
        return String(format: "%.2f", value)
    }
}

// MARK: - Macro indicators

private struct MacroSection: View {
    let indicators: [AdminMacroIndicator]
    let source: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            AdminSectionLabel(title: "МОНГОЛЫН ЭДИЙН ЗАСАГ")

            ForEach(indicators) { indicator in
                MacroRow(indicator: indicator)
            }

            // IMF series resolve their latest year independently, so show a
            // range when they differ instead of stamping every row with the
            // first indicator's year.
            if let source, let latest = indicators.map(\.year).max() {
                let earliest = indicators.map(\.year).min() ?? latest
                let yearLabel = earliest == latest
                    ? String(latest)
                    : "\(String(earliest))–\(String(latest))"
                Text("Эх сурвалж: \(source), \(yearLabel) оны үнэлгээ")
                    .font(.reflexBody(11))
                    .foregroundColor(.adminTextSecondary)
            }
        }
    }
}

private struct MacroRow: View {
    let indicator: AdminMacroIndicator

    // For inflation and unemployment a fall is good news; for GDP growth a
    // rise is. Colors follow the meaning, not the direction.
    private var isGoodWhenUp: Bool {
        indicator.code == "gdpGrowth"
    }

    private var title: String {
        switch indicator.code {
        case "inflation": return "Инфляци"
        case "gdpGrowth": return "Эдийн засгийн өсөлт"
        case "unemployment": return "Ажилгүйдэл"
        default: return indicator.code
        }
    }

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Text(title)
                .font(.reflexBody(13))
                .foregroundColor(.adminTextSecondary)

            Spacer()

            if let previousValue = indicator.previousValue, let previousYear = indicator.previousYear {
                Text("\(String(previousYear)): \(String(format: "%.1f%%", previousValue))")
                    .font(.reflexBody(11))
                    .foregroundColor(.adminTextSecondary)
            }

            Text(String(format: "%.1f%%", indicator.value))
                .font(.reflexBody(14, weight: .semibold))
                .foregroundColor(valueColor)
        }
        .padding(.vertical, 2)
    }

    private var valueColor: Color {
        guard let previousValue = indicator.previousValue else { return .adminTextPrimary }
        let rising = indicator.value > previousValue
        return rising == isGoodWhenUp ? .adminSuccess : .adminRed
    }
}
