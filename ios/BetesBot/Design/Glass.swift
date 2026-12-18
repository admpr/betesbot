import SwiftUI

/// Motion for navigation controls, after the Material 3 Expressive motion scheme.
/// Spatial springs move and resize views with a small overshoot. Effect springs change color and opacity without overshoot.
enum Motion {
    static let spatial = Animation.spring(duration: 0.42, bounce: 0.34)
    static let effects = Animation.spring(duration: 0.24, bounce: 0)
}

/// True when the system draws Liquid Glass (iOS 26 and later).
let hasLiquidGlass: Bool = {
    if #available(iOS 26, *) { return true }
    return false
}()

extension View {
    /// Puts the view on Liquid Glass. Before iOS 26 it uses a material with a hairline edge.
    @ViewBuilder
    func glassChrome<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            self.glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            self.background {
                ZStack {
                    shape.fill(.regularMaterial)
                    if let tint { shape.fill(tint.opacity(0.9)) }
                }
            }
            .overlay(shape.stroke(Paint.line.opacity(0.6), lineWidth: 0.6))
            .shadow(color: Paint.shadow.opacity(0.08), radius: 2, y: 1)
        }
    }
}

extension View {
    /// Gives a glass shape an identity, so the system morphs it into the shape with the same ID in the same `GlassGroup`.
    @ViewBuilder
    func glassID(_ id: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 26, *) {
            self.glassEffectID(id, in: namespace)
        } else {
            self
        }
    }
}

/// Groups glass controls so the system samples and animates them together.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}

/// A glass button whose corners morph while it is pressed: round buttons become squircles and squircles become round.
/// This is the Material 3 Expressive shape morph, drawn in Liquid Glass.
struct MorphGlassStyle: ButtonStyle {
    var rest: CGFloat
    var pressed: CGFloat
    var tint: Color? = nil
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let radius = configuration.isPressed && !reducedMotion ? pressed : rest
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .contentShape(shape)
            .glassChrome(in: shape, tint: tint, interactive: true)
            // Interactive glass scales itself on iOS 26. The fallback needs its own press feedback.
            .scaleEffect(configuration.isPressed && !hasLiquidGlass && !reducedMotion ? 0.94 : 1)
            .opacity(enabled ? 1 : 0.45)
            .animation(reducedMotion ? nil : Motion.spatial, value: configuration.isPressed)
    }
}

extension VerticalAlignment {
    private enum CapTop: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat { dimensions[.top] }
    }

    /// The top edge of capital letters and digits. Use it to align text of different sizes at the top.
    static let capTop = VerticalAlignment(CapTop.self)
}
