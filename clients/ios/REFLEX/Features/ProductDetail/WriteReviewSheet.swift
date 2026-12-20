import SwiftUI
import REFLEXCore

// MARK: - Write Review Sheet

/// Sheet for writing a product review
struct WriteReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    let productId: String
    let onSubmit: (ProductReview) -> Void

    @State private var rating: Int = 0
    @State private var title: String = ""
    @State private var comment: String = ""
    @State private var isSubmitting = false
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var isVerifiedPurchase = false

    @FocusState private var focusedField: Field?

    enum Field {
        case title, comment
    }

    private var isValid: Bool {
        rating > 0
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.lg) {
                    // Rating Section
                    VStack(spacing: Spacing.sm) {
                        Text("Бүтээгдэхүүнийг үнэлнэ үү")
                            .font(.reflexBody(14, weight: .medium))
                            .foregroundColor(.textPrimary)

                        InteractiveStarRating(rating: $rating)
                    }
                    .padding(.vertical, Spacing.md)

                    // Title Section (optional)
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("Гарчиг (заавал биш)")
                            .font(.reflexBody(12, weight: .medium))
                            .foregroundColor(.textSecondary)
                            .tracking(1)

                        TextField("Товч дүгнэлт...", text: $title)
                            .font(.reflexBody(14))
                            .padding(Spacing.md)
                            .background(
                                RoundedRectangle(cornerRadius: CornerRadius.medium)
                                    .fill(Color.backgroundSecondary)
                            )
                            .focused($focusedField, equals: .title)
                    }

                    // Comment Section (optional)
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("Сэтгэгдэл (заавал биш)")
                            .font(.reflexBody(12, weight: .medium))
                            .foregroundColor(.textSecondary)
                            .tracking(1)

                        TextEditor(text: $comment)
                            .font(.reflexBody(14))
                            .frame(minHeight: 100)
                            .padding(Spacing.sm)
                            .scrollContentBackground(.hidden)
                            .background(
                                RoundedRectangle(cornerRadius: CornerRadius.medium)
                                    .fill(Color.backgroundSecondary)
                            )
                            .focused($focusedField, equals: .comment)

                        Text("\(comment.count)/500")
                            .font(.reflexBody(11))
                            .foregroundColor(.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }

                    // Verified Purchase Badge
                    if isVerifiedPurchase {
                        HStack(spacing: Spacing.xs) {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundColor(.green)
                            Text("Баталгаажсан худалдан авалт")
                                .font(.reflexBody(13, weight: .medium))
                                .foregroundColor(.green)
                        }
                        .padding(Spacing.sm)
                        .background(
                            RoundedRectangle(cornerRadius: CornerRadius.small)
                                .fill(Color.green.opacity(0.1))
                        )
                    }

                    Spacer(minLength: 80)
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.top, Spacing.md)
            }
            .navigationTitle("Сэтгэгдэл бичих")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Болих") {
                        dismiss()
                    }
                    .foregroundColor(.textSecondary)
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        submitReview()
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text("Илгээх")
                                .fontWeight(.semibold)
                        }
                    }
                    .foregroundColor(.accent)
                    .disabled(!isValid || isSubmitting)
                }
            }
            .alert("Алдаа", isPresented: $showError) {
                Button("OK") {}
            } message: {
                Text(errorMessage)
            }
            .task {
                await checkVerifiedPurchase()
            }
        }
    }

    private func checkVerifiedPurchase() async {
        guard let userId = appState.currentUser?.id else { return }

        do {
            let verified = try await FeedbackService.shared.hasUserPurchased(
                productId: productId,
                userId: userId
            )
            await MainActor.run {
                isVerifiedPurchase = verified
            }
        } catch {
            print("Error checking purchase: \(error)")
        }
    }

    private func submitReview() {
        guard let user = appState.currentUser else {
            errorMessage = "Нэвтэрнэ үү"
            showError = true
            return
        }

        isSubmitting = true

        Task {
            do {
                let review = try await FeedbackService.shared.submitProductReview(
                    productId: productId,
                    userId: user.id,
                    userName: user.displayName,
                    rating: rating,
                    title: title.isEmpty ? nil : title,
                    comment: comment.isEmpty ? nil : String(comment.prefix(500)),
                    isVerifiedPurchase: isVerifiedPurchase
                )

                await MainActor.run {
                    isSubmitting = false
                    onSubmit(review)
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isSubmitting = false
                    errorMessage = "Сэтгэгдэл илгээхэд алдаа гарлаа. Дахин оролдоно уу."
                    showError = true
                }
            }
        }
    }
}

// MARK: - Interactive Star Rating

struct InteractiveStarRating: View {
    @Binding var rating: Int

    var body: some View {
        HStack(spacing: Spacing.sm) {
            ForEach(1...5, id: \.self) { star in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                        rating = star
                    }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    Image(systemName: star <= rating ? "star.fill" : "star")
                        .font(.system(size: 36))
                        .foregroundColor(star <= rating ? .yellow : .reflexGray)
                        .scaleEffect(star <= rating ? 1.1 : 1.0)
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Үнэлгээ: \(rating) од")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                if rating < 5 { rating += 1 }
            case .decrement:
                if rating > 1 { rating -= 1 }
            @unknown default:
                break
            }
        }
    }
}
