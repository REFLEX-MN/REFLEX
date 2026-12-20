import SwiftUI

/// Full-screen blocking version gate shared by the customer and admin apps.
/// No dismissal on purpose — outdated builds must not keep going.
public struct UpdateRequiredScreen: View {
    @Environment(\.openURL) private var openURL

    /// Small tracked label under the wordmark (e.g. "ADMIN"); nil hides it.
    let badge: String?
    let message: String
    /// Shown instead of the update button when `updateUrlString` is not a
    /// usable http(s) URL.
    let fallbackMessage: String
    let updateUrlString: String

    public init(
        badge: String? = nil,
        message: String,
        fallbackMessage: String,
        updateUrlString: String
    ) {
        self.badge = badge
        self.message = message
        self.fallbackMessage = fallbackMessage
        self.updateUrlString = updateUrlString
    }

    public var body: some View {
        ZStack {
            Color.backgroundPrimary
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ReflexWordmark(size: 48)

                if let badge {
                    Spacer().frame(height: 8)

                    Text(badge)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .tracking(6)
                }

                Spacer().frame(height: 32)

                Text("Шинэ хувилбар гарсан байна")
                    .font(.system(size: 20, weight: .semibold))
                    .multilineTextAlignment(.center)

                Spacer().frame(height: 12)

                Text(message)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Spacer().frame(height: 32)

                if let url = updateURL {
                    Button {
                        openURL(url)
                    } label: {
                        Text("Шинэчлэх")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(Color.accent)
                            .foregroundStyle(Color.onAccent)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                } else {
                    Text(fallbackMessage)
                        .font(.system(size: 15, weight: .medium))
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 32)
        }
    }

    private var updateURL: URL? {
        let raw = updateUrlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, let url = URL(string: raw), url.scheme?.hasPrefix("http") == true else {
            return nil
        }
        return url
    }
}
