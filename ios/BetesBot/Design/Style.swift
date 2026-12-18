import SwiftUI

enum Paint {
    static let canvas = Color(light: 0xF5F5F5, dark: 0x111111)
    static let paper = Color(light: 0xFFFFFF, dark: 0x242424)
    /// Modal sheets: a step lighter than `canvas`.
    static let sheet = Color(light: 0xFAFAFA, dark: 0x1A1A1A)
    static let inset = Color(light: 0xEFEFEF, dark: 0x262626)
    static let ink = Color(light: 0x171717, dark: 0xF5F5F5)
    static let dim = Color(light: 0x5C5C5C, dark: 0xC2C2C2)
    static let faint = Color(light: 0x6B6B6B, dark: 0xA8A8A8)
    static let line = Color(light: 0xE5E5E5, dark: 0x2E2E2E)
    static let tint = Color(light: 0x262626, dark: 0xE0E0E0)
    static let action = Color(light: 0x2B2B2B, dark: 0x474747)
    static let blue = Color(light: 0x333333, dark: 0xE0E0E0)
    static let sky = Color(light: 0xE8E8E8, dark: 0x2E2E2E)
    static let mist = Color(light: 0xEEEEEE, dark: 0x262626)
    static let green = Color(light: 0x007563, dark: 0x63DFC3)
    static let mint = Color(light: 0xD6F5E9, dark: 0x123C38)
    static let orange = Color(light: 0xA14B08, dark: 0xFFC284)
    static let apricot = Color(light: 0xFFEACD, dark: 0x482F22)
    static let violet = Color(light: 0x7343CD, dark: 0xC4A5FF)
    static let lilac = Color(light: 0xEDE6FF, dark: 0x382852)
    static let shadow = Color(light: 0x000000, dark: 0x000000)
}

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                  blue: Double(rgb & 255) / 255, opacity: 1)
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let color = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(color >> 16) / 255, green: CGFloat((color >> 8) & 255) / 255,
                           blue: CGFloat(color & 255) / 255, alpha: 1)
        })
    }
}

extension Font {
    static func rounded(_ style: TextStyle, _ weight: Weight = .semibold) -> Font {
        .system(style, design: .rounded, weight: weight)
    }
}

extension View {
    func surface(_ background: Color = Paint.paper, radius: CGFloat = 24, padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    func pageBackground() -> some View {
        self.background(Paint.sheet.ignoresSafeArea())
            .foregroundStyle(Paint.ink)
    }

    /// The sheet's inline title. The navigation bar has no fill: content scrolls under it
    /// and fades out with the system scroll edge effect.
    func sheetTitle(_ title: String) -> some View {
        self.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .softScrollEdges()
    }

    @ViewBuilder
    func softScrollEdges() -> some View {
        if #available(iOS 26, *) {
            self.scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            self
        }
    }

    /// The sheet's primary action. It floats over the bottom of the content and stays above the keyboard.
    /// On iOS 26 the content fades out under it, like under the navigation bar.
    @ViewBuilder
    func primaryAction(_ shown: Bool = true, @ViewBuilder _ content: () -> some View) -> some View {
        let bar = PrimaryBar(shown: shown, content: content())
        if #available(iOS 26, *) {
            self.safeAreaBar(edge: .bottom, spacing: 0) { bar }
        } else {
            self.safeAreaInset(edge: .bottom, spacing: 0) { bar }
        }
    }
}

struct TouchStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed && !reducedMotion ? 0.976 : 1)
            .animation(reducedMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

struct ActionStyle: ButtonStyle {
    var secondary = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.dynamicTypeSize) private var type
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: type.isAccessibilitySize ? 22 : 30, style: .continuous)
        configuration.label
            .font(.rounded(.headline, .bold))
            .multilineTextAlignment(.center)
            .padding(.vertical, type.isAccessibilitySize ? 12 : 4)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, type.isAccessibilitySize ? 18 : 12)
            .foregroundStyle(secondary ? Paint.tint : Color.white)
            .background(secondary ? Paint.sky : Paint.action, in: shape)
            .contentShape(shape)
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.45)
    }
}

struct SectionHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.rounded(.title3, .bold)).tracking(-0.3)
            Spacer(minLength: 4)
            trailing().font(.rounded(.subheadline)).foregroundStyle(Paint.tint)
        }
    }
}

struct TileIcon: View {
    let symbol: String
    var color = Paint.tint
    var background = Paint.sky
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(background, in: RoundedRectangle(cornerRadius: size * 0.34, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct Forward: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Paint.faint)
            .accessibilityHidden(true)
    }
}

struct RowLink: View {
    var icon: String
    var title: String
    var detail: String?
    var color = Paint.tint
    var fill = Paint.sky
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 13) {
                TileIcon(symbol: icon, color: color, background: fill, size: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.rounded(.body))
                    if let detail {
                        Text(detail).font(.subheadline).foregroundStyle(Paint.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                Forward()
            }
            .foregroundStyle(Paint.ink)
            .padding(.vertical, 9)
            .contentShape(.rect)
        }
        .buttonStyle(TouchStyle())
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Paint.line).frame(height: 0.7).accessibilityHidden(true) }
}

struct Footnote: View {
    let text: String
    var icon: String = "info.circle"

    init(_ text: String, icon: String = "info.circle") {
        self.text = text
        self.icon = icon
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: icon).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .foregroundStyle(Paint.dim)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PrimaryBar<Content: View>: View {
    let shown: Bool
    let content: Content

    var body: some View {
        if shown {
            VStack(spacing: 10) { content }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 10)
        }
    }
}

struct SheetBody<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        .pageBackground()
    }
}
