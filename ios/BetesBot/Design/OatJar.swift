import SwiftUI

/// A tiny serving illustration that stays legible at the size of a portion control.
struct OatJar: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 38, y: size.height / 46)
            func pill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
                      _ radius: CGFloat, _ fill: Color) {
                let box = CGRect(x: x, y: y, width: width, height: height)
                context.fill(Path(roundedRect: box, cornerRadius: radius), with: .color(fill))
            }
            func berry(_ x: CGFloat, _ y: CGFloat, _ color: Color) {
                pill(x, y, 9.5, 9.5, 5, color)
                pill(x + 1.8, y + 1.7, 4.1, 2.8, 1.5, .white.opacity(0.44))
                pill(x + 4.5, y + 4.1, 3.2, 2.8, 1.5, .black.opacity(0.25))
            }
            let rim = Color(rgb: 0xA6C3D7)
            let glass = Color(rgb: 0xE2F3F4)
            let oats = Color(rgb: 0xE5A662)
            let cream = Color(rgb: 0xFFF4DC)
            pill(3, 10, 32, 34, 8, rim)
            pill(4.5, 11, 29, 31, 7, glass)
            pill(6, 13, 26, 27, 6, Color(rgb: 0xFAC989))
            pill(6, 19, 26, 10, 1, cream)
            for x: CGFloat in [7, 14, 21, 28] {
                pill(x, 30, 2.5, 2, 1, oats)
                pill(x - 0.4, 17, 3.6, 2.2, 1, oats)
                pill(34 - x, 35, 3, 1.5, 1, oats)
            }
            pill(8, 17, 2.5, 19, 2, .white.opacity(0.61))
            pill(28, 19, 2, 12, 1, .white.opacity(0.44))
            pill(4, 7, 30, 9, 5, rim)
            pill(5.5, 8, 27, 6.5, 4, cream)
            berry(8, 3.5, Color(rgb: 0x354A9F))
            berry(20.8, 2, Color(rgb: 0x5577CC))
            berry(14.5, 0, Color(rgb: 0xE95E57))
            pill(4, 10, 30, 4, 2, glass.opacity(0.77))
            pill(6, 11, 22, 1.5, 1, .white)
        }
        .frame(width: 32, height: 39)
        .accessibilityHidden(true)
    }
}
