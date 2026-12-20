import SwiftUI

// v2.2 adaptive accent system: the semantic tokens below resolve per color
// scheme. Dark stays the locked v2.1 look (true black screens, white CTAs,
// #1F1F1F hairlines) and remains the app default; light inverts the ink
// (white screens, black CTAs, #E9E9E9 seams — mock "3 · Light theme").
// Brand red #E10600 is identical in both schemes and stays reserved for
// sale/discount badges, the live order-timeline dot, armed stock-alert chip
// borders and restock badges. Never red buttons, never red body text.
// Token names are stable — views consume the semantic tokens below, values
// are tuned here.

/// Adaptive token: dark value first (the brand default), light second.
/// Resolves through the UIKit trait collection, so `preferredColorScheme`
/// and the system setting both drive it. macOS exists only for `swift test`
/// (nothing renders there), so it keeps the dark value.
private func adaptive(dark: Color, light: Color) -> Color {
    #if canImport(UIKit)
    return Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .light ? UIColor(light) : UIColor(dark)
    })
    #else
    return dark
    #endif
}

public extension Color {
    // REFLEX Brand Colors
    static let reflexRed = Color(red: 225/255, green: 6/255, blue: 0/255) // #E10600 brand red
    static let reflexBlack = Color(red: 15/255, green: 15/255, blue: 15/255)
    static let reflexWhite = Color.white // photo-overlay ink, not theme-dependent

    // Extended Palette (legacy names, now adaptive: dark / light)
    static let reflexCream = adaptive(
        dark: Color(red: 10/255, green: 10/255, blue: 10/255), // #0A0A0A
        light: Color(red: 245/255, green: 245/255, blue: 245/255) // #F5F5F5
    ) // legacy name: surface
    static let reflexGray = adaptive(
        dark: Color(red: 154/255, green: 154/255, blue: 154/255), // #9A9A9A
        light: Color(red: 110/255, green: 110/255, blue: 110/255) // #6E6E6E
    )
    static let reflexHairline = adaptive(
        dark: Color(red: 31/255, green: 31/255, blue: 31/255), // #1F1F1F
        light: Color(red: 233/255, green: 233/255, blue: 233/255) // #E9E9E9
    )
    static let reflexLightGray = reflexHairline // legacy name: hairline fill

    // Semantic Colors (dark / light)
    static let textPrimary = adaptive(dark: .white, light: .black)
    static let textSecondary = reflexGray
    /// Struck-through / disabled ink (sold-out size chips).
    static let textDisabled = adaptive(
        dark: Color(white: 0.30),
        light: Color(white: 0.72)
    )
    static let backgroundPrimary = adaptive(dark: .black, light: .white) // true black / true white
    static let backgroundSecondary = reflexCream // #0A0A0A / #F5F5F5 surface (sheets, elevated rows)
    static let surface = reflexCream
    static let hairline = reflexHairline
    static let accent = adaptive(dark: .white, light: .black) // CTA fill (inverts per scheme)
    static let onAccent = adaptive(dark: .black, light: .white) // ink on CTA fills
    static let sale = textPrimary // sale price stays primary ink; the badge carries the red
    static let brandRed = reflexRed // badges, live dot, armed alert border only
    static let destructive = reflexGray // destructive/error reads as gray, never red
    static let success = adaptive(
        dark: Color(red: 52/255, green: 199/255, blue: 89/255), // #34C759
        light: Color(red: 30/255, green: 142/255, blue: 62/255) // darkened so it reads on white
    )
    /// Inactive tab-bar label: dimmer than textSecondary in dark, #9A9A9A in
    /// light (mock .nav span).
    static let tabInactive = adaptive(
        dark: Color(white: 0.4),
        light: Color(red: 154/255, green: 154/255, blue: 154/255)
    )
}

public extension ShapeStyle where Self == Color {
    static var reflex: Color { .accent }
}

// MARK: - Gradients
public extension LinearGradient {
    // Editorial scrim over photos: stays black in both schemes (photo ink is
    // not theme-dependent). Clear over the upper quarter, then deepens
    // smoothly so bottom-anchored titles (subtitle + two-line title + CTA)
    // always sit on readable scrim without a hard band.
    static let reflexFade = LinearGradient(
        stops: [
            .init(color: .black.opacity(0), location: 0),
            .init(color: .black.opacity(0), location: 0.25),
            .init(color: .black.opacity(0.30), location: 0.45),
            .init(color: .black.opacity(0.78), location: 1)
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    static let reflexRedGradient = LinearGradient(
        colors: [Color.accent, Color.accent.opacity(0.8)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}
