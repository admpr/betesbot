import SwiftUI

// Liquid Glass parts of the Assistant chat.

/// A chat bubble shape. The small corner is the tail: bottom left for BetesBot, bottom right for the person.
struct ChatBubbleShape: InsettableShape {
    var fromBot: Bool
    var radius: CGFloat = 20
    var tail: CGFloat = 5
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: fromBot ? tail : radius,
                               bottomTrailingRadius: fromBot ? radius : tail, topTrailingRadius: radius,
                               style: .continuous)
            .path(in: rect.insetBy(dx: inset, dy: inset))
    }

    func inset(by amount: CGFloat) -> ChatBubbleShape {
        var shape = self
        shape.inset += amount
        return shape
    }
}

/// Dark text for the white BetesBot bubble, which stays white in both themes.
enum BotBubbleInk {
    static let text = Color(rgb: 0x171717)
    static let muted = Color(rgb: 0x5C5C5C)
}

extension View {
    /// The white BetesBot bubble: a vertical gradient from #FFFFFF to #DDDDDD with a subtle light glow.
    /// It matches the prompt bubble on the Diary tab.
    func botBubble() -> some View {
        self.background {
            ChatBubbleShape(fromBot: true)
                .fill(LinearGradient(colors: [Color(rgb: 0xFFFFFF), Color(rgb: 0xDDDDDD)],
                                     startPoint: .top, endPoint: .bottom))
                .shadow(color: .white.opacity(0.14), radius: 14)
        }
    }

    /// A message from the person: a glass bubble with its tail at the bottom right.
    func personBubble() -> some View {
        self.glassChrome(in: ChatBubbleShape(fromBot: false), tint: Paint.action.opacity(0.6))
    }
}

/// A short question chip on glass.
struct GlassChip: View {
    let title: String
    var symbol: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                if let symbol { Image(systemName: symbol).font(.caption.weight(.bold)) }
            }
            .font(.rounded(.subheadline, .semibold))
            .foregroundStyle(Paint.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .glassChrome(in: Capsule(), interactive: true)
        }
        .buttonStyle(TouchStyle())
    }
}
