import SwiftUI
import UIKit
import REFLEXCore

struct MainTabView: View {
    @Environment(AppState.self) private var appState
    @State private var loadedTabs: Set<Tab> = [.home]

    var body: some View {
        @Bindable var state = appState

        // Keep tab roots alive so shop/home keep scroll position and
        // in-memory catalog state after their first visit. Hidden tabs
        // must not start their network work during Home launch.
        ZStack {
            ZStack { HomeView().id(state.homeNavigationRequestId) }
                .opacity(state.selectedTab == .home ? 1 : 0)
                .allowsHitTesting(state.selectedTab == .home)
                .accessibilityHidden(state.selectedTab != .home)
            if shouldLoad(.shop, selectedTab: state.selectedTab) {
                ZStack { ShopView() }
                    .opacity(state.selectedTab == .shop ? 1 : 0)
                    .allowsHitTesting(state.selectedTab == .shop)
                    .accessibilityHidden(state.selectedTab != .shop)
            }
            if shouldLoad(.search, selectedTab: state.selectedTab) {
                ZStack { SearchView() }
                    .opacity(state.selectedTab == .search ? 1 : 0)
                    .allowsHitTesting(state.selectedTab == .search)
                    .accessibilityHidden(state.selectedTab != .search)
            }
            if shouldLoad(.cart, selectedTab: state.selectedTab) {
                ZStack { CartView() }
                    .opacity(state.selectedTab == .cart ? 1 : 0)
                    .allowsHitTesting(state.selectedTab == .cart)
                    .accessibilityHidden(state.selectedTab != .cart)
            }
            if shouldLoad(.profile, selectedTab: state.selectedTab) {
                ZStack { ProfileView() }
                    .opacity(state.selectedTab == .profile ? 1 : 0)
                    .allowsHitTesting(state.selectedTab == .profile)
                    .accessibilityHidden(state.selectedTab != .profile)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Reserve the row's actual space inside this window's safe area.
            if !appState.hideTabBar {
                CustomTabBar(
                    selectedTab: $state.selectedTab,
                    hasUnreadOrderUpdates: appState.hasUnreadOrderUpdates
                )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Color.backgroundPrimary.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.2), value: appState.hideTabBar)
        .onAppear {
            loadedTabs.insert(state.selectedTab)
        }
        .onChange(of: state.selectedTab) { _, selectedTab in
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            loadedTabs.insert(selectedTab)
        }
    }

    private func shouldLoad(_ tab: Tab, selectedTab: Tab) -> Bool {
        tab == selectedTab || loadedTabs.contains(tab)
    }
}

// MARK: - Custom Tab Bar
struct CustomTabBar: View {
    @Binding var selectedTab: Tab
    let hasUnreadOrderUpdates: Bool

    var body: some View {
        // Mock .nav: five equal full-bleed columns, no count badges.
        HStack(spacing: 0) {
            ForEach(Tab.allCases, id: \.self) { tab in
                TabBarButton(
                    tab: tab,
                    isSelected: selectedTab == tab,
                    attentionDot: tab == .profile && hasUnreadOrderUpdates
                ) {
                    withAnimation(.reflexQuick) {
                        selectedTab = tab
                    }
                    // Haptic feedback
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            }
        }
        .frame(height: 44)
        .background(
            TabBarBackground()
        )
        .compactDynamicTypeLimit() // Prevent extreme scaling in tab bar
    }
}

// MARK: - Tab Bar Button
struct TabBarButton: View {
    let tab: Tab
    let isSelected: Bool
    let attentionDot: Bool
    let action: () -> Void

    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            // Locked v2.1 tab bar: text-only labels, no icons (mock .nav:
            // 10px regular, active white / inactive #666).
            ZStack(alignment: .topTrailing) {
                Text(tab.rawValue)
                    .font(.reflexBody(12))
                    .foregroundColor(isSelected ? .textPrimary : .tabInactive)
                    .scaleEffect(isPressed ? 0.92 : 1.0)
                    .animation(.reflexQuick, value: isPressed)

                if attentionDot {
                    OrderAttentionDot()
                        .offset(x: 12, y: -6)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(TabButtonStyle(isPressed: $isPressed))
        .accessibilityLabel(tabAccessibilityLabel)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint(isSelected ? "" : "Товшиж \(tab.rawValue) хэсэг рүү шилжих")
    }

    private var tabAccessibilityLabel: String {
        if attentionDot {
            return "\(tab.rawValue), шинэ захиалгын явц байна"
        }
        return tab.rawValue
    }
}

/// Brand-red live dot: unread order-progress signal (sanctioned red use).
struct OrderAttentionDot: View {
    var body: some View {
        Circle()
            .fill(Color.brandRed)
            .frame(width: 10, height: 10)
    }
}

// MARK: - Tab Bar Background
/// Mock .nav: a solid background bar with a single hairline on top. No
/// glass, no blur, no translucency — Irmuun's call ("fuck apple glass").
struct TabBarBackground: View {
    var body: some View {
        Rectangle()
            .fill(Color.backgroundPrimary)
            .overlay(alignment: .top) {
                // Hairlines are always drawn at 1pt (locked convention).
                Rectangle()
                    .fill(Color.hairline)
                    .frame(height: 1)
            }
            .ignoresSafeArea(edges: .bottom)
    }
}

// MARK: - Tab Button Style
struct TabButtonStyle: ButtonStyle {
    @Binding var isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, newValue in
                isPressed = newValue
            }
    }
}

#Preview {
    MainTabView()
        .environment(AppState())
}
