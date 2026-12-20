import SwiftUI
import REFLEXCore

// MARK: - Confetti Particle
struct ConfettiParticle: Identifiable {
    let id = UUID()
    var position: CGPoint
    var velocity: CGPoint
    var rotation: Double
    var rotationSpeed: Double
    var scale: CGFloat
    var color: Color
    var shape: ConfettiShape

    enum ConfettiShape: CaseIterable {
        case circle
        case rectangle
        case triangle
    }
}

// MARK: - Confetti View
/// Celebratory confetti animation for successful actions
struct ConfettiView: View {
    @State private var particles: [ConfettiParticle] = []
    @State private var timer: Timer?

    let colors: [Color] = [
        .reflexRed,
        .orange,
        .yellow,
        .green,
        .blue,
        .purple,
        .pink
    ]

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ForEach(particles) { particle in
                    ConfettiParticleView(particle: particle)
                }
            }
            .onAppear {
                startConfetti(in: geometry.size)
            }
            .onDisappear {
                stopConfetti()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func startConfetti(in size: CGSize) {
        // Create initial burst of particles
        for _ in 0..<50 {
            let particle = createParticle(at: CGPoint(x: size.width / 2, y: size.height * 0.3))
            particles.append(particle)
        }

        // Animate particles at 30fps (smooth enough, half the CPU work)
        timer = Timer.scheduledTimer(withTimeInterval: 1/30, repeats: true) { _ in
            updateParticles(in: size)
        }

        // Stop after 3 seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            stopConfetti()
        }
    }

    private func stopConfetti() {
        timer?.invalidate()
        timer = nil
    }

    private func createParticle(at position: CGPoint) -> ConfettiParticle {
        let angle = Double.random(in: -Double.pi...Double.pi)
        let speed = CGFloat.random(in: 200...500)

        return ConfettiParticle(
            position: position,
            velocity: CGPoint(
                x: cos(angle) * speed,
                y: sin(angle) * speed - 200 // Initial upward boost
            ),
            rotation: Double.random(in: 0...360),
            rotationSpeed: Double.random(in: -720...720),
            scale: CGFloat.random(in: 0.5...1.2),
            color: colors.randomElement() ?? .reflexRed,
            shape: ConfettiParticle.ConfettiShape.allCases.randomElement() ?? .circle
        )
    }

    private func updateParticles(in size: CGSize) {
        let gravity: CGFloat = 600
        let deltaTime: CGFloat = 1/60

        particles = particles.compactMap { particle in
            var updated = particle

            // Apply gravity
            updated.velocity.y += gravity * deltaTime

            // Apply air resistance
            updated.velocity.x *= 0.99
            updated.velocity.y *= 0.99

            // Update position
            updated.position.x += updated.velocity.x * deltaTime
            updated.position.y += updated.velocity.y * deltaTime

            // Update rotation
            updated.rotation += updated.rotationSpeed * Double(deltaTime)

            // Remove if off screen
            if updated.position.y > size.height + 50 {
                return nil
            }

            return updated
        }
    }
}

// MARK: - Confetti Particle View
struct ConfettiParticleView: View {
    let particle: ConfettiParticle

    var body: some View {
        Group {
            switch particle.shape {
            case .circle:
                Circle()
                    .fill(particle.color)
            case .rectangle:
                Rectangle()
                    .fill(particle.color)
            case .triangle:
                Triangle()
                    .fill(particle.color)
            }
        }
        .frame(width: 8 * particle.scale, height: 12 * particle.scale)
        .rotationEffect(.degrees(particle.rotation))
        .position(particle.position)
    }
}

// MARK: - Triangle Shape
struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Celebration Overlay
/// Full-screen celebration overlay with confetti and success message
struct CelebrationOverlay: View {
    let title: String
    let subtitle: String
    let onDismiss: () -> Void

    @State private var showContent = false
    @State private var showConfetti = false

    var body: some View {
        ZStack {
            // Semi-transparent background
            Color.black.opacity(0.3)
                .ignoresSafeArea()
                .onTapGesture {
                    onDismiss()
                }

            // Confetti
            if showConfetti {
                ConfettiView()
                    .ignoresSafeArea()
            }

            // Content Card
            VStack(spacing: Spacing.lg) {
                // Success Icon
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.15))
                        .frame(width: 100, height: 100)

                    Circle()
                        .fill(Color.green)
                        .frame(width: 70, height: 70)

                    Image(systemName: "checkmark")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundColor(.white)
                }
                .scaleEffect(showContent ? 1 : 0.5)
                .opacity(showContent ? 1 : 0)

                VStack(spacing: Spacing.xs) {
                    Text(title)
                        .font(.reflexDisplay(24, weight: .bold))
                        .foregroundColor(.textPrimary)

                    Text(subtitle)
                        .font(.reflexBody(15))
                        .foregroundColor(.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .opacity(showContent ? 1 : 0)
                .offset(y: showContent ? 0 : 20)

                // Continue Button
                Button(action: onDismiss) {
                    Text("ҮРГЭЛЖЛҮҮЛЭХ")
                        .font(.buttonText)
                        .tracking(2)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Spacing.md)
                        .background(
                            RoundedRectangle(cornerRadius: CornerRadius.medium)
                                .fill(Color.reflexRed)
                        )
                }
                .opacity(showContent ? 1 : 0)
                .offset(y: showContent ? 0 : 20)
            }
            .padding(Spacing.xl)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.xl)
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.1), radius: 20, y: 10)
            )
            .padding(.horizontal, Spacing.xl)
            .scaleEffect(showContent ? 1 : 0.9)
        }
        .onAppear {
            // Trigger haptic
            UINotificationFeedbackGenerator().notificationOccurred(.success)

            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                showContent = true
            }

            withAnimation(.easeOut(duration: 0.3).delay(0.2)) {
                showConfetti = true
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(subtitle)")
        .accessibilityAddTraits(.isModal)
    }
}

// MARK: - Order Success View
/// Dedicated success view for order completion
struct OrderSuccessView: View {
    let orderId: String
    let onContinueShopping: () -> Void
    let onViewOrder: () -> Void

    @State private var showContent = false
    @State private var showConfetti = false

    var body: some View {
        ZStack {
            Color.backgroundPrimary
                .ignoresSafeArea()

            // Confetti
            if showConfetti {
                ConfettiView()
                    .ignoresSafeArea()
            }

            VStack(spacing: Spacing.xl) {
                Spacer()

                // Success Icon
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.15))
                        .frame(width: 140, height: 140)

                    Circle()
                        .fill(Color.green)
                        .frame(width: 100, height: 100)

                    Image(systemName: "checkmark")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundColor(.white)
                }
                .scaleEffect(showContent ? 1 : 0.5)
                .opacity(showContent ? 1 : 0)

                VStack(spacing: Spacing.md) {
                    Text("Захиалга амжилттай!")
                        .font(.reflexDisplay(28, weight: .bold))
                        .foregroundColor(.textPrimary)

                    Text("Таны захиалга #\(orderId) амжилттай бүртгэгдлээ. Бид удахгүй тантай холбогдох болно.")
                        .font(.reflexBody(15))
                        .foregroundColor(.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, Spacing.lg)
                }
                .opacity(showContent ? 1 : 0)
                .offset(y: showContent ? 0 : 20)

                Spacer()

                // Buttons
                VStack(spacing: Spacing.md) {
                    Button(action: onViewOrder) {
                        Text("ЗАХИАЛГА ХАРАХ")
                            .font(.buttonText)
                            .tracking(2)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Spacing.md)
                            .background(
                                RoundedRectangle(cornerRadius: CornerRadius.medium)
                                    .fill(Color.reflexRed)
                            )
                    }

                    Button(action: onContinueShopping) {
                        Text("ДЭЛГҮҮР ҮРГЭЛЖЛҮҮЛЭХ")
                            .font(.buttonText)
                            .tracking(2)
                            .foregroundColor(.reflexRed)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Spacing.md)
                            .background(
                                RoundedRectangle(cornerRadius: CornerRadius.medium)
                                    .stroke(Color.reflexRed, lineWidth: 1.5)
                            )
                    }
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.bottom, Spacing.xl)
                .opacity(showContent ? 1 : 0)
                .offset(y: showContent ? 0 : 20)
            }
        }
        .onAppear {
            // Trigger success haptic
            UINotificationFeedbackGenerator().notificationOccurred(.success)

            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) {
                showContent = true
            }

            withAnimation(.easeOut(duration: 0.3).delay(0.3)) {
                showConfetti = true
            }
        }
        .navigationBarHidden(true)
    }
}

// MARK: - Preview
#Preview("Confetti") {
    ConfettiView()
}

#Preview("Celebration Overlay") {
    CelebrationOverlay(
        title: "Амжилттай!",
        subtitle: "Таны захиалга амжилттай баталгаажлаа"
    ) {
        print("Dismissed")
    }
}

#Preview("Order Success") {
    OrderSuccessView(
        orderId: "RF-2025-001234",
        onContinueShopping: {},
        onViewOrder: {}
    )
}
