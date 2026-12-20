import SwiftUI
import REFLEXCore

/// Hand-picked product group ("Намрын цуглуулга"): a manual home section
/// opened full screen by reflex://collection/<sectionId> links on the home
/// cover or a push. Shows the section's products from the home payload.
struct CollectionView: View {
    let sectionId: String
    @Environment(\.dismiss) private var dismiss
    @Namespace private var animation

    private var section: HomeProductSection? {
        ProductService.shared.homeSections.first { $0.id == sectionId }
    }

    var body: some View {
        ZStack {
            Color.backgroundPrimary
                .ignoresSafeArea()

            if let section, !section.products.isEmpty {
                ScrollView {
                    ScreenHeader(title: section.title, note: "\(section.products.count) бараа")
                    ProductGrid(products: section.products, namespace: animation)
                        .padding(.bottom, Spacing.md)
                }
            } else {
                Text("Одоогоор хоосон байна")
                    .font(.reflexBody(15))
                    .foregroundColor(.textSecondary)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            PlainNavButton {
                dismiss()
            }
        }
        .onAppear {
            AnalyticsService.trackScreen("Collection")
        }
    }
}
