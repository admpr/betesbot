import SwiftUI

/// The same silhouette as the app icon. The face is drawn separately so it can blink.
struct BotMark: View {
    var size: CGFloat = 50
    var animated = false
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var blink = false
    @State private var float = false

    var body: some View {
        ZStack {
            ZStack {
                BubbleShape()
                    .fill(.radialGradient(colors: [Color(rgb: 0x9E9E9E), Color(rgb: 0x6E6E6E),
                                                   Color(rgb: 0x4A4A4A), Color(rgb: 0x333333)],
                                          center: UnitPoint(x: 0.22, y: 0.1), startRadius: 0, endRadius: size * 0.91))
                    .shadow(color: Paint.action.opacity(0.2), radius: size * 0.1, y: size * 0.09)
                HStack(spacing: size * 0.17) {
                    ForEach(0..<2, id: \.self) { _ in
                        Capsule().fill(.white).frame(width: size * 0.114, height: size * 0.235)
                            .scaleEffect(x: 1, y: blink ? 0.11 : 1)
                    }
                }
                .offset(x: size * 0.016, y: -size * 0.01)
            }
            .rotationEffect(.degrees(float ? -6 : -10))
            .frame(width: size * 0.89, height: size * 0.8)
            .offset(y: size * 0.03)
            Glint().fill(Color.white)
                .shadow(color: Paint.action.opacity(0.18), radius: 2)
                .frame(width: size * 0.28, height: size * 0.32)
                .offset(x: size * 0.33, y: -size * 0.315)
        }
        .frame(width: size, height: size)
        .offset(y: float ? -size * 0.036 : 0)
        .accessibilityHidden(true)
        .task(id: animated && !reducedMotion) {
            guard animated && !reducedMotion else {
                blink = false
                float = false
                return
            }
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { float = true }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(4.5))
                    withAnimation(.easeInOut(duration: 0.09)) { blink = true }
                    try await Task.sleep(for: .milliseconds(130))
                    withAnimation(.easeOut(duration: 0.13)) { blink = false }
                } catch {
                    blink = false
                    break
                }
            }
        }
    }
}

private struct BubbleShape: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * rect.width, y: y * rect.height)
        }
        return Path { path in
            path.move(to: p(0.5, 0))
            path.addCurve(to: p(1, 0.52), control1: p(0.81, 0), control2: p(1, 0.23))
            path.addCurve(to: p(0.51, 1), control1: p(1, 0.81), control2: p(0.82, 1))
            path.addQuadCurve(to: p(0.23, 0.93), control: p(0.35, 1))
            path.addLine(to: p(0.05, 0.97))
            path.addQuadCurve(to: p(0.01, 0.91), control: p(-0.02, 0.99))
            path.addLine(to: p(0.056, 0.73))
            path.addQuadCurve(to: p(0, 0.5), control: p(0, 0.63))
            path.addCurve(to: p(0.5, 0), control1: p(0, 0.22), control2: p(0.21, 0))
            path.closeSubpath()
        }
    }
}

struct Glint: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: 0))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.midY),
                          control: CGPoint(x: rect.width * 0.55, y: rect.height * 0.46))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY),
                          control: CGPoint(x: rect.width * 0.55, y: rect.height * 0.54))
        path.addQuadCurve(to: CGPoint(x: 0, y: rect.midY),
                          control: CGPoint(x: rect.width * 0.45, y: rect.height * 0.54))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: 0),
                          control: CGPoint(x: rect.width * 0.45, y: rect.height * 0.46))
        return path
    }
}

/// The solid BetesBot silhouette with cut-out eyes, as a template image for the tab bar.
@MainActor
enum BotGlyph {
    static let image: UIImage = {
        let size: CGFloat = 27
        let body = size * 0.89
        let glyph = ZStack {
            BubbleShape().fill(.black)
            HStack(spacing: body * 0.19) {
                ForEach(0..<2, id: \.self) { _ in
                    Capsule().fill(.black).frame(width: body * 0.128, height: body * 0.264)
                }
            }
            .offset(x: body * 0.018, y: -body * 0.011)
            .blendMode(.destinationOut)
        }
        .compositingGroup()
        .frame(width: body, height: size * 0.8)
        .rotationEffect(.degrees(-8))
        .frame(width: size, height: size)
        let renderer = ImageRenderer(content: glyph)
        renderer.scale = 3
        return (renderer.uiImage ?? UIImage()).withRenderingMode(.alwaysTemplate)
    }()
}
