import SwiftUI
import REFLEXCore

// MARK: - Help View
struct HelpView: View {
    var body: some View {
        List {
            Section("Түгээмэл асуултууд") {
                HelpRow(question: "Хэрхэн захиалга өгөх вэ?", answer: "Бүтээгдэхүүнээ сонгоод размер сонгон сагсанд нэмнэ үү. Дараа нь төлбөрөө төлж захиалгаа баталгаажуулна уу.")
                HelpRow(question: "Буцаалт хэрхэн хийх вэ?", answer: "Худалдан авалт хийснээс хойш 7 хоногийн дотор бүтээгдэхүүнийг буцаах боломжтой. Манай дэлгүүрт биечлэн хандана уу.")
                HelpRow(question: "Хүргэлтийн хугацаа хэд вэ?", answer: "Улаанбаатар хотод 1-3 өдрийн хугацаанд хүргэнэ.")
            }
        }
        .navigationTitle("Тусламж")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct HelpRow: View {
    let question: String
    let answer: String
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Button {
                withAnimation(.reflexQuick) {
                    isExpanded.toggle()
                }
            } label: {
                HStack {
                    Text(question)
                        .font(.reflexBody(15, weight: .medium))
                        .foregroundColor(.textPrimary)
                        .multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 14))
                        .foregroundColor(.textSecondary)
                }
            }

            if isExpanded {
                Text(answer)
                    .font(.reflexBody(14))
                    .foregroundColor(.textSecondary)
                    .padding(.top, Spacing.xxs)
            }
        }
        .padding(.vertical, Spacing.xxs)
    }
}

// MARK: - Contact View
struct ContactView: View {
    var body: some View {
        List {
            Section {
                // Tappable phone row
                Button {
                    if let url = StorefrontInfo.phoneURL {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    HStack(spacing: Spacing.md) {
                        Image(systemName: "phone.fill")
                            .font(.system(size: 18))
                            .foregroundColor(.textSecondary)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Утас")
                                .font(.reflexBody(12))
                                .foregroundColor(.textSecondary)
                            Text(StorefrontInfo.phone)
                                .font(.reflexBody(15, weight: .medium))
                                .foregroundColor(.textPrimary)
                        }

                        Spacer()

                        Image(systemName: "phone.arrow.up.right")
                            .font(.system(size: 14))
                            .foregroundColor(.textSecondary)
                    }
                    .padding(.vertical, Spacing.xxs)
                }

                // Tappable Facebook row
                Button {
                    if let url = URL(string: StorefrontInfo.facebookPage) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    HStack(spacing: Spacing.md) {
                        Image(systemName: "network")
                            .font(.system(size: 18))
                            .foregroundColor(.textSecondary)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Facebook")
                                .font(.reflexBody(12))
                                .foregroundColor(.textSecondary)
                            Text(StorefrontInfo.facebookPage)
                                .font(.reflexBody(15, weight: .medium))
                                .foregroundColor(.textPrimary)
                        }

                        Spacer()

                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 14))
                            .foregroundColor(.textSecondary)
                    }
                    .padding(.vertical, Spacing.xxs)
                }

                // Tappable address row - opens Google Maps
                Button {
                    openInGoogleMaps()
                } label: {
                    HStack(spacing: Spacing.md) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 18))
                            .foregroundColor(.textSecondary)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Хаяг")
                                .font(.reflexBody(12))
                                .foregroundColor(.textSecondary)
                            Text(StorefrontInfo.address)
                                .font(.reflexBody(15))
                                .foregroundColor(.textPrimary)
                                .multilineTextAlignment(.leading)
                        }

                        Spacer()

                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 14))
                            .foregroundColor(.textSecondary)
                    }
                    .padding(.vertical, Spacing.xxs)
                }

                // Explicit Google Maps link row
                Button {
                    openInGoogleMaps()
                } label: {
                    HStack(spacing: Spacing.md) {
                        Image(systemName: "map")
                            .font(.system(size: 18))
                            .foregroundColor(.textSecondary)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Google Maps")
                                .font(.reflexBody(12))
                                .foregroundColor(.textSecondary)
                            Text(StorefrontInfo.googleMapsShareURLString)
                                .font(.reflexBody(15, weight: .medium))
                                .foregroundColor(.textPrimary)
                                .multilineTextAlignment(.leading)
                        }

                        Spacer()

                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 14))
                            .foregroundColor(.textSecondary)
                    }
                    .padding(.vertical, Spacing.xxs)
                }
            }

            Section {
                ContactRow(icon: "clock", title: "Ажлын цаг", value: StorefrontInfo.businessHours)
            }
        }
        .navigationTitle("Холбоо барих")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func openInGoogleMaps() {
        // Try Google Maps app first
        if let url = StorefrontInfo.googleMapsAppURL, UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
            return
        }

        // Fall back to Google Maps web
        if let webURL = StorefrontInfo.googleMapsWebURL {
            UIApplication.shared.open(webURL)
        }
    }
}

struct ContactRow: View {
    let icon: String
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: Spacing.md) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(.textSecondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.reflexBody(12))
                    .foregroundColor(.textSecondary)
                Text(value)
                    .font(.reflexBody(15))
                    .foregroundColor(.textPrimary)
            }
        }
        .padding(.vertical, Spacing.xxs)
    }
}

// MARK: - Terms View
struct TermsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                TermsSection(title: "1. Ерөнхий зүйл", content: "REFLEX аппликейшныг ашигласнаар та энэхүү нөхцөлийг бүрэн хүлээн зөвшөөрч байна. Бид нөхцөлд өөрчлөлт оруулах эрхтэй бөгөөд өөрчлөлт орсон тохиолдолд аппликейшнээр мэдэгдэнэ.\n\nСүүлд шинэчилсэн: 2025.01.01")

                TermsSection(title: "2. Бүтээгдэхүүн", content: "Бүтээгдэхүүний зураг нь лавлах зориулалттай. Дэлгэцний тохиргооноос хамааран өнгө бага зэрэг ялгаатай харагдаж болно. Размер нь стандарт хэмжээсээр тодорхойлогдоно. Бүтээгдэхүүний нөөц хязгаарлагдмал.")

                TermsSection(title: "3. Үнэ, төлбөр", content: "Бүх үнэ Монгол төгрөгөөр илэрхийлэгдэнэ. Үнэ урьдчилан мэдэгдэлгүй өөрчлөгдөж болно. Төлбөр зөвхөн QPay-ээр хийгдэнэ. Бид таны картын мэдээллийг хадгалдаггүй. Захиалга төлбөр амжилттай төлөгдсөний дараа баталгаажна.")

                TermsSection(title: "4. Захиалга", content: "Захиалга баталгаажсан тухай мэдэгдэл аппликейшнээр илгээгдэнэ. Бүтээгдэхүүн дууссан тохиолдолд захиалгыг цуцлах эрхтэй. Төлбөр төлөгдсөний дараа захиалга цуцлагдахгүй.")

                TermsSection(title: "5. Хүргэлт", content: "Улаанбаатар хотод 1-3 ажлын өдөрт хүргэнэ. Хүргэлтийн төлбөр 6,000₮. Дэлгүүрээс авах үнэгүй. Давагдашгүй хүчин зүйлээс үүдсэн саатлын хариуцлага хүлээхгүй.")

                TermsSection(title: "6. Оюуны өмч", content: "REFLEX-ийн лого, брэнд, зураг зэрэг бүх контент хамгаалагдсан. Хэрэглэгч зөвшөөрөлгүй хуулбарлах, түгээхийг хориглоно.")

                TermsSection(title: "7. Хариуцлага", content: "Аппликейшн \"байгаа байдлаар\" нийлүүлэгдэнэ. Шууд бус хохирлын хариуцлага хүлээхгүй. Хариуцлагын дээд хэмжээ захиалгын үнээр хязгаарлагдана. Гуравдагч талын үйлчилгээний (QPay, хүргэлт) хариуцлага хүлээхгүй.")

                TermsSection(title: "8. Нууцлал", content: "Утасны дугаар зөвхөн нэвтрэхэд ашиглагдана. Хаяг зөвхөн хүргэлтэд ашиглагдана. Төлбөр QPay-ээр аюулгүй боловсруулагдана. Аппын сайжруулалтад аналитик ашиглана. Таны мэдээллийг гуравдагч талд худалдахгүй.")

                TermsSection(
                    title: "9. Холбоо барих",
                    content: "Facebook: \(StorefrontInfo.facebookPage)\nУтас: \(StorefrontInfo.phone)\nХаяг: \(StorefrontInfo.address)\nGoogle Maps: \(StorefrontInfo.googleMapsShareURLString)"
                )
            }
            .padding(Spacing.screenPadding)
            .padding(.bottom, 110)
        }
        .background(Color.backgroundPrimary)
        .navigationTitle("Үйлчилгээний нөхцөл")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TermsSection: View {
    let title: String
    let content: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(title)
                .font(.reflexBody(16, weight: .semibold))
                .foregroundColor(.textPrimary)
            Text(content)
                .font(.reflexBody(14))
                .foregroundColor(.textSecondary)
                .lineSpacing(4)
        }
    }
}
