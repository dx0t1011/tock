import AppKit
import SwiftUI

/// Визуальный язык Tock: чёрная база, матовое стекло, бургунди как единственный акцент.
enum Theme {
    static let black = Color(red: 0.016, green: 0.016, blue: 0.02)
    static let graphite = Color(red: 0.055, green: 0.055, blue: 0.062)

    static let burgundy = Color(red: 109.0 / 255, green: 0, blue: 26.0 / 255)
    static let burgundyGlow = Color(red: 168.0 / 255, green: 26.0 / 255, blue: 60.0 / 255)

    static let text = Color.white
    static let secondary = Color.white.opacity(0.58)
    static let tertiary = Color.white.opacity(0.32)

    static let surface = Color.white.opacity(0.042)
    static let surfaceHigh = Color.white.opacity(0.075)
    static let hairline = Color.white.opacity(0.09)
    static let hairlineStrong = Color.white.opacity(0.16)

    static let corner: CGFloat = 22
    static let cornerSmall: CGFloat = 14

    static var windowBackground: NSColor { NSColor(red: 0.016, green: 0.016, blue: 0.02, alpha: 1) }
}

/// Карточка из матового стекла: тонкая светлая обводка, мягкая тень, размытие подложки.
private struct GlassSurface: ViewModifier {
    var padding: CGFloat = 18
    var radius: CGFloat = Theme.corner

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(Theme.surface)
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.45), radius: 18, y: 10)
    }
}

extension View {
    func glassCard(padding: CGFloat = 18, radius: CGFloat = Theme.corner) -> some View {
        modifier(GlassSurface(padding: padding, radius: radius))
    }
}

/// Контейнер-карточка из матового стекла.
struct GlassCard<Content: View>: View {
    var padding: CGFloat = 18
    var radius: CGFloat = Theme.corner
    @ViewBuilder var content: Content

    var body: some View {
        content.glassCard(padding: padding, radius: radius)
    }
}

/// Крупный заголовок экрана со вторичной подписью — как в референсах.
struct PageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 30, weight: .bold, design: .default))
                .tracking(-0.6)
                .foregroundStyle(Theme.text)
            Text(subtitle)
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Подпись группы внутри экрана.
struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(1.1)
            .foregroundStyle(Theme.tertiary)
    }
}

/// Главная кнопка — белая пилюля, как на референсе Pricing.
struct PillButtonStyle: ButtonStyle {
    var filled = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(filled ? Color.black : Theme.text)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background {
                Capsule().fill(filled ? Color.white : Theme.surfaceHigh)
            }
            .overlay {
                Capsule().strokeBorder(filled ? .clear : Theme.hairlineStrong, lineWidth: 1)
            }
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// Бургунди-кнопка для главного действия.
struct AccentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background {
                Capsule().fill(Theme.burgundy)
            }
            .overlay {
                Capsule().strokeBorder(Theme.burgundyGlow.opacity(0.55), lineWidth: 1)
            }
            .shadow(color: Theme.burgundyGlow.opacity(0.35), radius: 12, y: 4)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Круглая кнопка-иконка в боковой колонке.
struct SidebarIcon: View {
    let systemName: String
    let isActive: Bool
    let title: String

    var body: some View {
        ZStack {
            Circle()
                .fill(isActive ? Theme.burgundy : Theme.surface)
                .overlay {
                    Circle().strokeBorder(isActive ? Theme.burgundyGlow.opacity(0.7) : Theme.hairline, lineWidth: 1)
                }
            if isActive {
                Circle()
                    .fill(Theme.burgundyGlow.opacity(0.45))
                    .blur(radius: 12)
            }
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isActive ? Color.white : Theme.secondary)
        }
        .frame(width: 42, height: 42)
        .help(title)
        .accessibilityLabel(title)
    }
}
