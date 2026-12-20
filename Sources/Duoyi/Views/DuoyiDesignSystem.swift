import SwiftUI

struct DuoyiTheme: Sendable {
    let colorScheme: ColorScheme

    var isDark: Bool { colorScheme == .dark }

    // MARK: - Radii
    static let windowRadius: CGFloat = 16
    static let cardRadius: CGFloat = 12
    static let subCardRadius: CGFloat = 8
    static let controlRadius: CGFloat = 6

    // MARK: - Brand & Semantic Accents
    var brandAccent: Color {
        isDark
            ? Color(red: 0.365, green: 0.565, blue: 0.945) // #5D90F1 Soft Indigo
            : Color(red: 0.184, green: 0.400, blue: 0.910) // #2F66E8 Refined Cobalt
    }

    var confirmedGreen: Color {
        isDark
            ? Color(red: 0.204, green: 0.827, blue: 0.600) // #34D399
            : Color(red: 0.086, green: 0.639, blue: 0.290) // #16A34A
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

    var primaryButtonGradient: LinearGradient {
        LinearGradient(
            colors: isDark
                ? [Color(red: 0.341, green: 0.541, blue: 0.949), Color(red: 0.243, green: 0.439, blue: 0.886)]
                : [Color(red: 0.231, green: 0.455, blue: 0.949), Color(red: 0.149, green: 0.357, blue: 0.878)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    var primaryButtonShadow: Color {
        brandAccent.opacity(isDark ? 0.28 : 0.26)
    }

    // MARK: - Surface Colors (Porcelain Slate / Midnight Slate)
    var windowTint: Color {
        isDark
            ? Color(red: 0.098, green: 0.112, blue: 0.142).opacity(0.84)
            : Color(red: 0.945, green: 0.958, blue: 0.980).opacity(0.76)
    }

    var windowStroke: Color {
        isDark
            ? Color.white.opacity(0.13)
            : Color(red: 0.68, green: 0.75, blue: 0.86).opacity(0.45)
    }

    var containerStroke: Color {
        isDark
            ? Color(red: 0.45, green: 0.55, blue: 0.74).opacity(0.22)
            : Color(red: 0.76, green: 0.82, blue: 0.91).opacity(0.70)
    }

    var containerShadow: Color {
        isDark
            ? Color.black.opacity(0.26)
            : Color(red: 0.10, green: 0.18, blue: 0.35).opacity(0.055)
    }

    var hairline: Color {
        isDark
            ? Color(red: 0.55, green: 0.65, blue: 0.82).opacity(0.16)
            : Color(red: 0.72, green: 0.79, blue: 0.89).opacity(0.45)
    }

    var sourceSurface: Color {
        isDark
            ? Color(red: 0.148, green: 0.164, blue: 0.198)
            : Color(red: 0.996, green: 0.998, blue: 1.0)
    }

    var sourceHeaderTint: Color {
        isDark
            ? Color.white.opacity(0.022)
            : Color(red: 0.980, green: 0.986, blue: 0.995)
    }

    var targetSurface: Color {
        isDark
            ? Color(red: 0.118, green: 0.136, blue: 0.174)
            : Color(red: 0.945, green: 0.962, blue: 0.990)
    }

    var targetHeaderTint: Color {
        isDark
            ? Color(red: 0.104, green: 0.124, blue: 0.164)
            : Color(red: 0.922, green: 0.945, blue: 0.984)
    }

    var subSurface: Color {
        isDark
            ? Color.white.opacity(0.048)
            : Color.white.opacity(0.80)
    }

    var subSurfaceBorder: Color {
        isDark
            ? Color(red: 0.50, green: 0.60, blue: 0.80).opacity(0.18)
            : Color(red: 0.78, green: 0.84, blue: 0.93).opacity(0.65)
    }

    var drawerSurface: Color {
        isDark
            ? Color(red: 0.092, green: 0.108, blue: 0.142).opacity(0.86)
            : Color(red: 0.916, green: 0.939, blue: 0.978).opacity(0.55)
    }

    var sourceDrawerSurface: Color {
        isDark
            ? Color(red: 0.125, green: 0.140, blue: 0.172).opacity(0.85)
            : Color(red: 0.964, green: 0.974, blue: 0.990).opacity(0.75)
    }

    var pillFill: Color {
        isDark
            ? Color.white.opacity(0.075)
            : Color(red: 0.14, green: 0.24, blue: 0.44).opacity(0.055)
    }

    var pillHoverFill: Color {
        isDark
            ? Color.white.opacity(0.13)
            : Color(red: 0.14, green: 0.24, blue: 0.44).opacity(0.095)
    }

    var iconHoverFill: Color {
        isDark
            ? Color.white.opacity(0.095)
            : Color(red: 0.14, green: 0.24, blue: 0.44).opacity(0.07)
    }

    var accentSoftFill: Color {
        brandAccent.opacity(isDark ? 0.20 : 0.11)
    }

    var accentHoverFill: Color {
        brandAccent.opacity(isDark ? 0.28 : 0.17)
    }

    var greenSoftFill: Color {
        confirmedGreen.opacity(isDark ? 0.20 : 0.12)
    }

    var badgeMutedFill: Color {
        isDark
            ? Color.white.opacity(0.085)
            : Color(red: 0.14, green: 0.24, blue: 0.44).opacity(0.06)
    }
}

struct HoverIconButton: View {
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
    private var hoverState = State(initialValue: false)
    private var isHovered: Bool {
        get { hoverState.wrappedValue }
        nonmutating set { hoverState.wrappedValue = newValue }
    }

    init(
        systemName: String,
        size: CGFloat = 26,
        iconSize: CGFloat = 12.5,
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
    private var resolvedActiveColor: Color { activeColor ?? theme.brandAccent }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: iconWeight))
                .foregroundStyle(foregroundColor)
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: DuoyiTheme.controlRadius, style: .continuous)
                        .fill(backgroundColor)
                )
                .contentShape(RoundedRectangle(cornerRadius: DuoyiTheme.controlRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.42 : 1.0)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .help(helpText)
        .accessibilityLabel(accessibilityText)
    }

    private var foregroundColor: Color {
        if isActive {
            return resolvedActiveColor
        }
        return isHovered && !isDisabled ? .primary : .secondary
    }

    private var backgroundColor: Color {
        guard !isDisabled else { return .clear }
        if isActive {
            return resolvedActiveColor.opacity(theme.isDark ? (isHovered ? 0.28 : 0.20) : (isHovered ? 0.17 : 0.11))
        }
        return isHovered ? theme.iconHoverFill : .clear
    }
}

struct HoverPillButton: View {
    let title: String
    let systemName: String
    let isConfirmed: Bool
    let helpText: String
    let accessibilityText: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var hoverState = State(initialValue: false)
    private var isHovered: Bool {
        get { hoverState.wrappedValue }
        nonmutating set { hoverState.wrappedValue = newValue }
    }

    init(
        title: String,
        systemName: String,
        isConfirmed: Bool = false,
        helpText: String,
        accessibilityText: String? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemName = systemName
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
            .foregroundStyle(isConfirmed ? theme.confirmedGreen : (isHovered ? .primary : .secondary))
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(
                Capsule(style: .continuous)
                    .fill(isConfirmed ? theme.greenSoftFill : (isHovered ? theme.pillHoverFill : theme.pillFill))
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .help(helpText)
        .accessibilityLabel(accessibilityText)
    }
}

struct HoverIconMenuLabel: View {
    let systemName: String
    let size: CGFloat
    let iconSize: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    private var hoverState = State(initialValue: false)
    private var isHovered: Bool {
        get { hoverState.wrappedValue }
        nonmutating set { hoverState.wrappedValue = newValue }
    }

    init(systemName: String, size: CGFloat = 26, iconSize: CGFloat = 12.5) {
        self.systemName = systemName
        self.size = size
        self.iconSize = iconSize
    }

    private var theme: DuoyiTheme { DuoyiTheme(colorScheme: colorScheme) }

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: iconSize, weight: .medium))
            .foregroundStyle(isHovered ? .primary : .secondary)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: DuoyiTheme.controlRadius, style: .continuous)
                    .fill(isHovered ? theme.iconHoverFill : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: DuoyiTheme.controlRadius, style: .continuous))
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovered = hovering
                }
            }
    }
}

struct HoverCapsuleMenuLabel: View {
    let systemName: String?
    let title: String
    let isEmphasized: Bool

    @Environment(\.colorScheme) private var colorScheme
    private var hoverState = State(initialValue: false)
    private var isHovered: Bool {
        get { hoverState.wrappedValue }
        nonmutating set { hoverState.wrappedValue = newValue }
    }

    init(systemName: String? = nil, title: String, isEmphasized: Bool = false) {
        self.systemName = systemName
        self.title = title
        self.isEmphasized = isEmphasized
    }

    private var theme: DuoyiTheme { DuoyiTheme(colorScheme: colorScheme) }

    var body: some View {
        HStack(spacing: 4) {
            if let systemName {
                Image(systemName: systemName)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 8.5, weight: .bold))
                .opacity(0.65)
        }
        .foregroundStyle(isEmphasized ? theme.brandAccent : (isHovered ? .primary : .secondary))
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(
            Capsule(style: .continuous)
                .fill(
                    isEmphasized
                        ? (isHovered ? theme.accentHoverFill : theme.accentSoftFill)
                        : (isHovered ? theme.pillHoverFill : theme.pillFill)
                )
        )
        .contentShape(Capsule())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}

struct HoverShareIconLabel: View {
    let isDisabled: Bool

    @Environment(\.colorScheme) private var colorScheme
    private var hoverState = State(initialValue: false)
    private var isHovered: Bool {
        get { hoverState.wrappedValue }
        nonmutating set { hoverState.wrappedValue = newValue }
    }

    private var theme: DuoyiTheme { DuoyiTheme(colorScheme: colorScheme) }

    var body: some View {
        Image(systemName: "square.and.arrow.up")
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(isHovered && !isDisabled ? .primary : .secondary)
            .frame(width: 26, height: 26)
            .background(
                RoundedRectangle(cornerRadius: DuoyiTheme.controlRadius, style: .continuous)
                    .fill(isHovered && !isDisabled ? theme.iconHoverFill : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: DuoyiTheme.controlRadius, style: .continuous))
            .opacity(isDisabled ? 0.42 : 1.0)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovered = hovering
                }
            }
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
            .frame(minWidth: 36)
            .padding(.horizontal, 5)
            .frame(height: 18)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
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
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(theme.badgeMutedFill)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(theme.hairline, lineWidth: 1)
            }
    }
}
