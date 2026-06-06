import SwiftUI
import UIKit

/// Dark editorial palette: OLED pitch-black background, subtle surface lift for cards,
/// high-contrast text hierarchy, and a #ff5307 orange accent reserved for primary CTAs and selected states.
enum HarnessTheme {
    static let cornerRadius: CGFloat = 12

    static var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    /// #000000 — seamless with device bezels and Dynamic Island on OLED.
    static let background = Color.black
    /// #0A0A0A — minimal lift for bubbles/cards while staying near-black.
    static let surface = Color(red: 0.039, green: 0.039, blue: 0.039)
    static let accent = Color(red: 1.0, green: 0.325, blue: 0.027)
    static let textPrimary = Color.white.opacity(0.92)
    static let textSecondary = Color.white.opacity(0.42)
    static let divider = Color.white.opacity(0.08)

    // MARK: - Typeface (SF Pro Text / SF Pro Display via system font)

    /// Apple auto-selects SF Pro Display for larger sizes (~20pt+) and SF Pro Text for smaller.
    /// Headlines and wordmarks — 17–40pt, semibold by default.
    static func displayFont(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    /// Chat, lists, and controls — SF Pro Text at 16–17pt.
    static func bodyFont(_ size: CGFloat = 17, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    static func captionFont(_ size: CGFloat = 12, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    /// UIKit chrome (nav bar titles, etc.) — SF Pro via UIFont.systemFont.
    static func uiFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        UIFont.systemFont(ofSize: size, weight: weight)
    }
}

struct HarnessScreenBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(HarnessTheme.background.ignoresSafeArea())
    }
}

extension View {
    func harnessScreen() -> some View {
        modifier(HarnessScreenBackground())
    }

    /// Floating chat composer: unified glass capsule.
    func harnessComposerCapsule() -> some View {
        glassEffect(.regular.interactive(), in: Capsule())
    }

    func harnessComposerShape(cornerRadius: CGFloat) -> some View {
        glassEffect(
            .regular.interactive(),
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }

    func harnessSurfaceBackground() -> some View {
        background(HarnessTheme.surface, in: HarnessTheme.shape)
    }

    func harnessToolCard() -> some View {
        background(HarnessTheme.surface, in: HarnessTheme.shape)
            .overlay {
                HarnessTheme.shape.strokeBorder(HarnessTheme.divider, lineWidth: 1)
            }
    }
}

/// Navigation bar appearance for the chat shell.
enum HarnessChromeAppearance {
    private static var didApply = false

    private enum UIKitPalette {
        static let textPrimary = UIColor(white: 1.0, alpha: 0.92)
        static let accent = UIColor(red: 1.0, green: 0.325, blue: 0.027, alpha: 1.0)
    }

    static func applyIfNeeded() {
        guard !didApply else { return }
        didApply = true
        apply()
    }

    private static func apply() {
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = .black
        navAppearance.shadowColor = .clear
        let inlineTitle = HarnessTheme.uiFont(size: 17, weight: .semibold)
        let largeTitle = HarnessTheme.uiFont(size: 34, weight: .bold)
        navAppearance.titleTextAttributes = [
            .foregroundColor: UIKitPalette.textPrimary,
            .font: inlineTitle
        ]
        navAppearance.largeTitleTextAttributes = [
            .foregroundColor: UIKitPalette.textPrimary,
            .font: largeTitle
        ]

        let navigationBar = UINavigationBar.appearance()
        navigationBar.tintColor = UIKitPalette.accent
        navigationBar.standardAppearance = navAppearance
        navigationBar.scrollEdgeAppearance = navAppearance
        navigationBar.compactAppearance = navAppearance
    }
}
