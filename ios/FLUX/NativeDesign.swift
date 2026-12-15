import SwiftUI

struct NativeDesign {
    let canvas: Color
    let well: Color
    let hairline: Color
    let ink: Color
    let secondary: Color
    let tertiary: Color
    let tint: Color
    let glow: Color
    let ember: Color
    let mist: Color
    let glass: Color
    let clearGlass: Color
    let rim: Color
    let sheen: Color
    let shadow: Color
    let aurora: [Color]

    static let page = 16.0
    static let heroPage = 20.0
    static let gap = 14.0
    static let panelPadding = 18.0
    static let tileRadius = 24.0
    static let panelRadius = 26.0
    static let heroRadius = 30.0
    static let rowHeight = 54.0
    static let detailRowHeight = 66.0
    static let controlHeight = 52.0

    static let actionInk = Color(hex: 0x1a1206)

    static let positive = Color(light: 0x2e9a5e, dark: 0x4cc98a)
    static let caution = Color(light: 0xd4840f, dark: 0xf2b544)
    static let critical = Color(light: 0xd6404e, dark: 0xff7070)
    static let info = Color(light: 0x3a74d0, dark: 0x6ea2f0)
    static let violet = Color(light: 0x7a5bd6, dark: 0xa48cf0)
    static let teal = Color(light: 0x16958a, dark: 0x3cc7b8)
    static let rose = Color(light: 0xd84a6b, dark: 0xf47a95)
    static let slate = Color(light: 0x6b7585, dark: 0x9aa3b2)

    static let light = NativeDesign(
        canvas: Color(hex: 0xf5f4f1), well: Color(hex: 0xe9e8e4), hairline: Color(hex: 0x111113).opacity(0.08),
        ink: Color(hex: 0x111113), secondary: Color(hex: 0x6b6b72), tertiary: Color(hex: 0xb4b4b9),
        tint: Color(hex: 0xb4791f), glow: Color(hex: 0xf4cd82), ember: Color(hex: 0xe6a33e),
        mist: Color(hex: 0xdfe7ee),
        glass: .white.opacity(0.70), clearGlass: .white.opacity(0.52),
        rim: .white, sheen: .white.opacity(0.65), shadow: Color(hex: 0x3b2a10).opacity(0.08),
        aurora: [
            Color(hex: 0xd6e2ee), Color(hex: 0xf3e6d2), Color(hex: 0xf6d394),
            Color(hex: 0xe9edf1), Color(hex: 0xf4ece0), Color(hex: 0xf6e2bd),
            Color(hex: 0xf5f4f1), Color(hex: 0xf5f4f1), Color(hex: 0xf5f4f1),
        ]
    )

    static let dark = NativeDesign(
        canvas: Color(hex: 0x09090b), well: Color(hex: 0x2a2a30), hairline: .white.opacity(0.11),
        ink: Color(hex: 0xf5f5f7), secondary: Color(hex: 0xa1a1a9), tertiary: Color(hex: 0x62626a),
        tint: Color(hex: 0xebb65e), glow: Color(hex: 0xf5cf8a), ember: Color(hex: 0xe39a3a),
        mist: Color(hex: 0x121821),
        glass: Color(hex: 0x222227).opacity(0.80), clearGlass: Color(hex: 0x222227).opacity(0.62),
        rim: .white.opacity(0.20), sheen: .white.opacity(0.06), shadow: .black.opacity(0.40),
        aurora: [
            Color(hex: 0x0f1724), Color(hex: 0x1a1510), Color(hex: 0x33240c),
            Color(hex: 0x0b0e13), Color(hex: 0x110f0d), Color(hex: 0x1c150b),
            Color(hex: 0x09090b), Color(hex: 0x09090b), Color(hex: 0x09090b),
        ]
    )

    /// Green → amber → red, for resource and quota levels in the 0...1 range.
    static func level(_ fraction: Double) -> Color {
        switch fraction {
        case ..<0.6: positive
        case ..<0.85: caution
        default: critical
        }
    }
}

extension Color {
    fileprivate init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 255) / 255,
            green: Double((hex >> 8) & 255) / 255,
            blue: Double(hex & 255) / 255
        )
    }

    fileprivate init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255,
                alpha: 1
            )
        })
    }
}

extension EnvironmentValues {
    var native: NativeDesign { colorScheme == .dark ? .dark : .light }
}

extension Font {
    /// Rounded figures for headline numbers.
    static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

// MARK: - Background

struct NativeBackground: View {
    @Environment(\.native) private var palette
    @Environment(\.colorScheme) private var scheme
    @Environment(\.panelBranding) private var branding

    var scenic = false

    var body: some View {
        let height: CGFloat = scenic ? 600 : 360

        ZStack(alignment: .top) {
            palette.canvas

            MeshGradient(
                width: 3, height: 3,
                points: [
                    [0, 0], [0.55, 0], [1, 0],
                    [0, 0.45], [0.62, 0.38], [1, 0.5],
                    [0, 1], [0.5, 1], [1, 1],
                ],
                colors: palette.aurora
            )
            .frame(height: height)
            .mask {
                LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: 0.55),
                    .init(color: .clear, location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }

            if let wallpaper = branding.wallpaper(for: scheme) {
                GeometryReader { bounds in
                    Image(uiImage: wallpaper)
                        .resizable().scaledToFill()
                        .frame(width: bounds.size.width, height: bounds.size.height)
                        .clipped()
                        .overlay(palette.canvas.opacity(scheme == .dark ? 0.72 : 0.62))
                }
            }

            RadialGradient(
                colors: [palette.glow.opacity(scheme == .dark ? 0.22 : 0.45), .clear],
                center: UnitPoint(x: 0.92, y: scenic ? 0.22 : 0.18),
                startRadius: 1,
                endRadius: scenic ? 260 : 170
            )
            .frame(height: height)
            .blendMode(scheme == .dark ? .screen : .normal)

            RadialGradient(
                colors: [NativeDesign.info.opacity(scheme == .dark ? 0.10 : 0.08), .clear],
                center: UnitPoint(x: 0.05, y: 0.02),
                startRadius: 1,
                endRadius: scenic ? 280 : 200
            )
            .frame(height: height)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: - Surfaces

struct NativePanel<Content: View>: View {
    @Environment(\.native) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var radius = NativeDesign.panelRadius
    var clear = false
    var padding = NativeDesign.panelPadding
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background {
                ZStack {
                    if reduceTransparency {
                        shape.fill(palette.canvas)
                    } else {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(clear ? palette.clearGlass : palette.glass)
                        shape.fill(LinearGradient(
                            colors: [palette.sheen, .clear],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.45)
                        ))
                    }
                }
                .compositingGroup()
                .shadow(color: palette.shadow, radius: 1, x: 0, y: 1)
                .shadow(color: palette.shadow, radius: 22, x: 0, y: 12)
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [palette.rim, palette.rim.opacity(0.18)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
                .allowsHitTesting(false)
            }
    }
}

struct NativePrimaryButton: ButtonStyle {
    @Environment(\.native) private var palette
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: NativeDesign.controlHeight)
            .foregroundStyle(isEnabled ? NativeDesign.actionInk
                : (scheme == .dark ? palette.glow.opacity(0.5) : NativeDesign.actionInk.opacity(0.4)))
            .background {
                Capsule()
                    .fill(LinearGradient(colors: [palette.glow, palette.ember], startPoint: .top, endPoint: .bottom))
                    .opacity(isEnabled ? 1 : (scheme == .dark ? 0.14 : 0.38))
                    .overlay {
                        Capsule().strokeBorder(
                            LinearGradient(colors: [.white.opacity(isEnabled ? 0.7 : (scheme == .dark ? 0.12 : 0.35)), .white.opacity(0)], startPoint: .top, endPoint: .bottom),
                            lineWidth: 1
                        )
                    }
                    .shadow(
                        color: palette.ember.opacity(isEnabled ? (configuration.isPressed ? 0.18 : 0.38) : 0),
                        radius: 16, x: 0, y: 8
                    )
            }
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}

/// A rounded, tinted symbol tile in the style of iOS Settings.
struct NativeIconBadge: View {
    enum Style { case solid, soft }

    @Environment(\.colorScheme) private var scheme

    let systemImage: String
    var tint: Color
    var size: CGFloat = 30
    var style = Style.solid

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)

        ZStack {
            switch style {
            case .solid:
                shape.fill(LinearGradient(
                    colors: [tint.mix(with: .white, by: 0.18), tint],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                shape.strokeBorder(.white.opacity(0.22), lineWidth: 0.5)
            case .soft:
                shape.fill(tint.opacity(scheme == .dark ? 0.2 : 0.13))
                shape.strokeBorder(tint.opacity(scheme == .dark ? 0.26 : 0.16), lineWidth: 0.5)
            }
            Image(systemName: systemImage)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(style == .solid ? Color.white : tint)
                .symbolRenderingMode(.monochrome)
        }
        .frame(width: size, height: size)
        .shadow(color: style == .solid ? tint.opacity(0.28) : .clear, radius: 4, x: 0, y: 2)
        .accessibilityHidden(true)
    }
}

/// Header row used at the top of content cards.
struct NativeCardHeader<Trailing: View>: View {
    @Environment(\.native) private var palette

    let title: String
    let systemImage: String
    var tint: Color
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            NativeIconBadge(systemImage: systemImage, tint: tint, size: 30, style: .soft)
            Text(title).font(.headline).foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension NativeCardHeader where Trailing == EmptyView {
    init(title: String, systemImage: String, tint: Color) {
        self.init(title: title, systemImage: systemImage, tint: tint) { EmptyView() }
    }
}

/// Small count capsule for card headers.
struct NativeCountPill: View {
    @Environment(\.native) private var palette
    let count: Int

    var body: some View {
        Text(count.formatted())
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(palette.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(palette.well.opacity(0.8), in: Capsule())
    }
}

/// Compact figure tile for summary panels.
struct NativeStatTile: View {
    @Environment(\.native) private var palette
    @Environment(\.colorScheme) private var scheme
    let title: String
    let value: String
    var tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.display(22))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
            Text(title).font(.caption.weight(.medium)).foregroundStyle(palette.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(tint.opacity(scheme == .dark ? 0.14 : 0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct NativeSectionTitle: View {
    @Environment(\.native) private var palette
    let title: String

    var body: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(palette.secondary)
            .textCase(.uppercase)
            .padding(.leading, NativeDesign.panelPadding)
            .padding(.top, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Status

struct NativeStatusDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let color: Color
    var pulsing = false
    var size: CGFloat = 8

    @State private var expanded = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .background {
                if pulsing && !reduceMotion {
                    Circle()
                        .fill(color.opacity(0.45))
                        .scaleEffect(expanded ? 2.6 : 1)
                        .opacity(expanded ? 0 : 1)
                }
            }
            .shadow(color: color.opacity(0.55), radius: pulsing ? 3 : 0)
            .onAppear {
                guard pulsing, !reduceMotion else { return }
                withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { expanded = true }
            }
            .accessibilityHidden(true)
    }
}

struct NativeStatusBadge: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let color: Color
    var pulsing = false

    var body: some View {
        HStack(spacing: 6) {
            NativeStatusDot(color: color, pulsing: pulsing, size: 6)
            Text(title).font(.caption.weight(.semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(color.opacity(scheme == .dark ? 0.18 : 0.12), in: Capsule())
        .fixedSize()
    }
}

// MARK: - Measures

struct NativeMeter: View {
    @Environment(\.native) private var palette
    let value: Double
    var tint: Color?
    var height: CGFloat = 6

    var body: some View {
        let fraction = min(max(value.isFinite ? value : 0, 0), 1)
        let color = tint ?? NativeDesign.level(fraction)

        GeometryReader { bounds in
            ZStack(alignment: .leading) {
                Capsule().fill(palette.well)
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.75), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: fraction > 0 ? max(height, bounds.size.width * fraction) : 0)
                    .shadow(color: color.opacity(0.35), radius: 3, x: 0, y: 0)
            }
        }
        .frame(height: height)
        .animation(.smooth(duration: 0.5), value: fraction)
    }
}

struct NativeRing<Label: View>: View {
    @Environment(\.native) private var palette
    let progress: Double?
    var lineWidth: CGFloat = 10
    var colors: [Color]?
    @ViewBuilder var label: Label

    var body: some View {
        let fraction = min(max(progress ?? 0, 0), 1)

        ZStack {
            Circle().stroke(palette.well.opacity(0.9), lineWidth: lineWidth)
            if progress != nil {
                Circle()
                    .trim(from: 0, to: max(fraction, 0.004))
                    .stroke(
                        AngularGradient(
                            colors: colors ?? [palette.glow, palette.ember, palette.tint],
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360 * max(fraction, 0.05))
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: (colors?.last ?? palette.ember).opacity(0.35), radius: 6)
            }
            label
        }
        .padding(lineWidth / 2)
        .animation(.smooth(duration: 0.8), value: fraction)
    }
}

/// Floating capsule chip in Liquid Glass.
struct NativeChip: View {
    @Environment(\.native) private var palette
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.footnote.weight(.medium))
            .foregroundStyle(palette.ink.opacity(0.85))
            .labelStyle(NativeChipLabelStyle(tint: palette.tint))
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .glassEffect(.regular, in: .capsule)
    }
}

private struct NativeChipLabelStyle: LabelStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.foregroundStyle(tint).imageScale(.small)
            configuration.title
        }
    }
}

// MARK: - Rows

/// Settings-style navigation row with a tinted badge.
struct NativeRowLabel: View {
    @Environment(\.native) private var palette

    let title: String
    var subtitle: String?
    let systemImage: String
    var tint: Color
    var showsChevron = true
    var badgeStyle = NativeIconBadge.Style.soft

    var body: some View {
        HStack(spacing: 13) {
            NativeIconBadge(systemImage: systemImage, tint: tint, size: 32, style: badgeStyle)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(palette.ink)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(palette.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, NativeDesign.panelPadding)
        .padding(.vertical, subtitle == nil ? 0 : 8)
        .frame(minHeight: NativeDesign.rowHeight)
        .contentShape(Rectangle())
    }
}

/// Subtle highlight for tappable panel rows.
struct NativePressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.62 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.spring(duration: 0.22, bounce: 0.25), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == NativePressableStyle {
    static var pressable: NativePressableStyle { NativePressableStyle() }
}

// MARK: - States

struct NativeEmptyState: View {
    @Environment(\.native) private var palette

    let title: String
    let systemImage: String
    let message: String

    var body: some View {
        NativePanel {
            VStack(spacing: 10) {
                ZStack {
                    Circle().fill(palette.tint.opacity(0.10)).frame(width: 64, height: 64)
                    Circle().fill(palette.tint.opacity(0.10)).frame(width: 46, height: 46)
                    Image(systemName: systemImage)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(palette.tint)
                }
                .padding(.bottom, 4)
                .accessibilityHidden(true)
                Text(title).font(.headline).foregroundStyle(palette.ink)
                Text(message).font(.subheadline).foregroundStyle(palette.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }
}

struct NativeLoading: View {
    @Environment(\.native) private var palette
    let title: String
    var minHeight: CGFloat = 200

    var body: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.large).tint(palette.tint)
            Text(title).font(.subheadline).foregroundStyle(palette.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: minHeight)
        .accessibilityElement(children: .combine)
    }
}

struct NativeMessage: View {
    @Environment(\.native) private var palette
    let text: String

    var body: some View {
        Label {
            Text(text).foregroundStyle(palette.secondary)
        } icon: {
            Image(systemName: "info.circle.fill").foregroundStyle(palette.tint)
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("panel.message")
    }
}

struct NativeCallout: View {
    enum Tone { case info, success, warning, critical }

    @Environment(\.native) private var palette
    let text: String
    var tone = Tone.info

    private var color: Color {
        switch tone {
        case .info: palette.tint
        case .success: NativeDesign.positive
        case .warning: NativeDesign.caution
        case .critical: NativeDesign.critical
        }
    }

    private var symbol: String {
        switch tone {
        case .info: "info.circle.fill"
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .critical: "xmark.octagon.fill"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).foregroundStyle(palette.ink.opacity(0.88))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(color.opacity(0.11), in: shape)
        .overlay { shape.strokeBorder(color.opacity(0.22), lineWidth: 0.75) }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("panel.message")
    }
}

struct NativeDivider: View {
    @Environment(\.native) private var palette
    var inset = 0.0

    var body: some View {
        Rectangle().fill(palette.hairline).frame(height: 0.5)
            .padding(.leading, inset)
            .accessibilityHidden(true)
    }
}
