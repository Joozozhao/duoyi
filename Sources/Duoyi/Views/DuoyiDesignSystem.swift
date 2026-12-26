import SwiftUI

struct DuoyiTheme: Sendable {
    let colorScheme: ColorScheme

    var isDark: Bool { colorScheme == .dark }

    // MARK: - Concentric Spatial Radii (macOS 27.3)
    static let windowRadius: CGFloat = 22
    static let platterRadius: CGFloat = 16
    static let subPlatterRadius: CGFloat = 13
    static let trayRadius: CGFloat = 11

    // MARK: - Brand & Semantic Accents
    var brandAccent: Color {
        isDark
            ? Color(red: 0.369, green: 0.573, blue: 0.965) // #5E92F6
            : Color(red: 0.169, green: 0.392, blue: 0.925) // #2B64EC
    }

    var confirmedGreen: Color {
        isDark
            ? Color(red: 0.204, green: 0.827, blue: 0.600) // #34D399
            : Color(red: 0.082, green: 0.620, blue: 0.278) // #159E47
    }

    var localEngineTint: Color {
        isDark
            ? Color(red: 0.176, green: 0.831, blue: 0.749) // #2DD4BF
            : Color(red: 0.051, green: 0.580, blue: 0.533) // #0D9488
    }

    var googleEngineTint: Color {
        brandAccent
    }

    var warningAmber: Color {
        isDark
            ? Color(red: 0.984, green: 0.749, blue: 0.141) // #FBBF24
            : Color(red: 0.851, green: 0.467, blue: 0.024) // #D97706
    }

    // MARK: - macOS 27.3 Ambient Backdrop & High-Contrast Spatial Platters
    var windowAmbientWash: Color {
        isDark
            ? Color(red: 0.082, green: 0.098, blue: 0.136).opacity(0.60)
            : Color(red: 0.940, green: 0.960, blue: 0.992).opacity(0.46)
    }

    var windowSpecularStroke: LinearGradient {
        LinearGradient(
            colors: isDark
                ? [Color.white.opacity(0.24), Color.white.opacity(0.08)]
                : [Color.white.opacity(0.88), Color(red: 0.62, green: 0.71, blue: 0.86).opacity(0.35)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var sourcePlatterFill: Color {
        isDark
            ? Color.white.opacity(0.075)
            : Color.white.opacity(0.78)
    }

    var targetPlatterFill: Color {
        isDark
            ? Color(red: 0.36, green: 0.55, blue: 0.98).opacity(0.095)
            : Color(red: 0.925, green: 0.952, blue: 1.0).opacity(0.72)
    }

    var targetPlatterBaseDark: Color {
        isDark
            ? Color.white.opacity(0.045)
            : Color.clear
    }

    var subPlatterFill: Color {
        isDark
            ? Color.white.opacity(0.068)
            : Color.white.opacity(0.76)
    }

    var platterSpecularRim: LinearGradient {
        LinearGradient(
            colors: isDark
                ? [Color.white.opacity(0.20), Color.white.opacity(0.05)]
                : [Color.white.opacity(0.92), Color(red: 0.55, green: 0.65, blue: 0.82).opacity(0.20)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var platterShadow: Color {
        isDark
            ? Color.black.opacity(0.28)
            : Color(red: 0.08, green: 0.16, blue: 0.36).opacity(0.06)
    }

    var insetTrayFill: Color {
        isDark
            ? Color.black.opacity(0.22)
            : Color(red: 0.12, green: 0.22, blue: 0.44).opacity(0.040)
    }

    var insetTrayBorder: Color {
        isDark
            ? Color.white.opacity(0.08)
            : Color.white.opacity(0.65)
    }

    var hairline: Color {
        isDark
            ? Color.white.opacity(0.10)
            : Color(red: 0.12, green: 0.22, blue: 0.44).opacity(0.08)
    }

    var badgeMutedFill: Color {
        isDark
            ? Color.white.opacity(0.10)
            : Color(red: 0.12, green: 0.22, blue: 0.44).opacity(0.065)
    }

    var accentSoftFill: Color {
        brandAccent.opacity(isDark ? 0.22 : 0.12)
    }

    var rowHoverFill: Color {
        isDark
            ? Color.white.opacity(0.08)
            : Color(red: 0.12, green: 0.22, blue: 0.44).opacity(0.06)
    }
}

// MARK: - Native macOS 27.3 Liquid Glass Controls

struct GlassCircleButton: View {
    let systemName: String
    let size: CGFloat
    let iconSize: CGFloat
    let iconWeight: Font.Weight
    let isActive: Bool
    let activeColor: Color?
    let helpText: String
    let accessibilityText: String
    let isDisabled: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    init(
        systemName: String,
        size: CGFloat = 28,
        iconSize: CGFloat = 12,
        iconWeight: Font.Weight = .medium,
        isActive: Bool = false,
        activeColor: Color? = nil,
        helpText: String,
        accessibilityText: String? = nil,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.systemName = systemName
        self.size = size
        self.iconSize = iconSize
        self.iconWeight = iconWeight
        self.isActive = isActive
        self.activeColor = activeColor
        self.helpText = helpText
        self.accessibilityText = accessibilityText ?? helpText
        self.isDisabled = isDisabled
        self.action = action
    }

    private var theme: DuoyiTheme { DuoyiTheme(colorScheme: colorScheme) }
    private var resolvedTint: Color { activeColor ?? theme.brandAccent }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: iconWeight))
                .foregroundStyle(isActive ? Color.white : .primary)
                .frame(width: size, height: size)
                .glassEffect(
                    isActive
                        ? .regular.tint(resolvedTint).interactive()
                        : .regular.interactive(),
                    in: .circle
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.42 : 1.0)
        .help(helpText)
        .accessibilityLabel(accessibilityText)
    }
}

struct GlassPillButton: View {
    let title: String
    let systemName: String
    let height: CGFloat
    let isConfirmed: Bool
    let helpText: String
    let accessibilityText: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    init(
        title: String,
        systemName: String,
        height: CGFloat = 24,
        isConfirmed: Bool = false,
        helpText: String,
        accessibilityText: String? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemName = systemName
        self.height = height
        self.isConfirmed = isConfirmed
        self.helpText = helpText
        self.accessibilityText = accessibilityText ?? title
        self.action = action
    }

    private var theme: DuoyiTheme { DuoyiTheme(colorScheme: colorScheme) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemName)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(isConfirmed ? Color.white : .primary)
            .padding(.horizontal, 9)
            .frame(height: height)
            .glassEffect(
                isConfirmed
                    ? .regular.tint(theme.confirmedGreen).interactive()
                    : .regular.interactive(),
                in: .capsule
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(helpText)
        .accessibilityLabel(accessibilityText)
    }
}

struct GlassCircleMenuLabel: View {
    let systemName: String
    let size: CGFloat
    let iconSize: CGFloat

    init(systemName: String, size: CGFloat = 28, iconSize: CGFloat = 12) {
        self.systemName = systemName
        self.size = size
        self.iconSize = iconSize
    }

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: iconSize, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: size, height: size)
            .glassEffect(.regular.interactive(), in: .circle)
            .contentShape(Circle())
    }
}

struct GlassCapsuleMenuLabel: View {
    let systemName: String?
    let title: String
    let height: CGFloat
    let tintColor: Color?

    init(
        systemName: String? = nil,
        title: String,
        height: CGFloat = 28,
        tintColor: Color? = nil
    ) {
        self.systemName = systemName
        self.title = title
        self.height = height
        self.tintColor = tintColor
    }

    var body: some View {
        HStack(spacing: 4.5) {
            if let systemName {
                Image(systemName: systemName)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 8.5, weight: .bold))
                .opacity(0.65)
        }
        .foregroundStyle(tintColor != nil ? Color.white : .primary)
        .padding(.horizontal, 10)
        .frame(height: height)
        .glassEffect(
            tintColor.map { .regular.tint($0).interactive() } ?? .regular.interactive(),
            in: .capsule
        )
        .contentShape(Capsule())
    }
}

struct GlassShareCircleLabel: View {
    let isDisabled: Bool

    var body: some View {
        Image(systemName: "square.and.arrow.up")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: 28, height: 28)
            .glassEffect(.regular.interactive(), in: .circle)
            .contentShape(Circle())
            .opacity(isDisabled ? 0.42 : 1.0)
    }
}

struct PartOfSpeechBadge: View {
    let label: String
    let isAccent: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var theme: DuoyiTheme { DuoyiTheme(colorScheme: colorScheme) }

    var body: some View {
        Text(label)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(isAccent ? theme.brandAccent : .secondary)
            .lineLimit(1)
            .frame(minWidth: 38)
            .padding(.horizontal, 6)
            .frame(height: 19)
            .background(
                Capsule(style: .continuous)
                    .fill(isAccent ? theme.accentSoftFill : theme.badgeMutedFill)
            )
    }
}

struct KeyCapBadge: View {
    let keys: String

    @Environment(\.colorScheme) private var colorScheme

    private var theme: DuoyiTheme { DuoyiTheme(colorScheme: colorScheme) }

    var body: some View {
        Text(keys)
            .font(.system(size: 11.5, weight: .medium, design: .rounded))
            .foregroundStyle(.primary.opacity(0.78))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .fill(theme.badgeMutedFill)
            )
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(theme.hairline, lineWidth: 0.75)
            }
    }
}
