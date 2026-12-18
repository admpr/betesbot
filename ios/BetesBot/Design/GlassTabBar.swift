import SwiftUI

/// The bottom bar. It replaces the system tab bar, so it can morph between two states in Liquid Glass:
/// - Diary: a tab capsule (Diary, Assistant) and a round add button on the right.
/// - Assistant: one round Diary button, a large chat field and a send button. The add button morphs into the send button.
/// All glass shapes are in one container and have stable glass IDs, so the system morphs one state into the other.
struct GlassTabBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass
    @FocusState private var typing: Bool

    private let height: CGFloat = 62

    var body: some View {
        let chat = model.tab == .assistant
        GlassGroup(spacing: 12) {
            HStack(alignment: .bottom, spacing: 10) {
                if chat {
                    diaryButton
                    field
                    sendButton
                } else {
                    tabs
                    Spacer(minLength: 0)
                    addButton
                }
            }
        }
        .padding(.horizontal, 21)
        .padding(.top, 6)
        .padding(.bottom, typing ? 8 : 0)
        .animation(reduceMotion ? nil : Motion.spatial, value: chat)
        .animation(reduceMotion ? nil : Motion.spatial, value: model.quickAdd)
        .sensoryFeedback(.selection, trigger: model.tab)
        .onChange(of: typing) { _, value in model.composing = value }
        .onChange(of: model.tab) { _, tab in if tab != .assistant { typing = false } }
    }

    // MARK: Diary state

    private var tabs: some View {
        HStack(spacing: 0) {
            tab(.diary, title: "Diary") { Image(systemName: "book.pages").symbolVariant(.fill) }
            tab(.assistant, title: "Assistant") { Image(uiImage: BotGlyph.image) }
        }
        .padding(4)
        .frame(height: height)
        .glassChrome(in: Capsule())
        .glassID("tabs", in: glass)
    }

    private func tab(_ tab: AppTab, title: String, @ViewBuilder icon: () -> some View) -> some View {
        let selected = model.tab == tab
        return Button { select(tab) } label: {
            VStack(spacing: 2) {
                icon().font(.system(size: 19, weight: .semibold)).frame(height: 24)
                Text(title).font(.rounded(.caption2, .semibold))
            }
            .foregroundStyle(selected ? Paint.ink : Paint.dim)
            .frame(width: 92, height: height - 8)
            .background { if selected { Capsule().fill(Paint.ink.opacity(0.1)) } }
            .contentShape(Capsule())
        }
        .buttonStyle(TouchStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("tab.\(tab.rawValue)")
    }

    /// The add button. While the quick add card is open, the same glass shape is the card.
    private var addButton: some View {
        ZStack(alignment: .bottomTrailing) {
            if model.quickAdd {
                QuickAddCard()
                    .glassChrome(in: RoundedRectangle(cornerRadius: QuickAddCard.radius, style: .continuous))
                    .glassID("action", in: glass)
                    .transition(hasLiquidGlass ? .opacity : .scale(scale: 0.3, anchor: .bottomTrailing).combined(with: .opacity))
            } else {
                Button { model.quickAdd = true } label: {
                    Image(systemName: "plus").font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Paint.ink)
                        .frame(width: height, height: height)
                }
                .buttonStyle(MorphGlassStyle(rest: height / 2, pressed: height / 2))
                .glassID("action", in: glass)
                .accessibilityLabel("Add entry").accessibilityIdentifier("tab.Add")
            }
        }
        // The bar keeps the size of the button. The open card grows up and to the left.
        .frame(width: height, height: height, alignment: .bottomTrailing)
        .zIndex(1)
    }

    // MARK: Assistant state

    private var diaryButton: some View {
        Button { select(.diary) } label: {
            Image(systemName: "book.pages").symbolVariant(.fill)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Paint.ink)
                .frame(width: 54, height: 54)
        }
        .buttonStyle(MorphGlassStyle(rest: 27, pressed: 17))
        .glassID("tabs", in: glass)
        .accessibilityLabel("Diary").accessibilityIdentifier("tab.Diary")
    }

    private var field: some View {
        @Bindable var model = model
        return TextField(model.demoAI.chatEnabled ? "Ask about the demo" : "Ask BetesBot", text: $model.chatDraft, axis: .vertical)
            .font(.rounded(.body, .medium))
            .lineLimit(1...5)
            .focused($typing)
            .padding(.horizontal, 20).padding(.vertical, 15)
            .frame(minHeight: 54)
            .contentShape(.rect)
            .onTapGesture { typing = true }
            .glassChrome(in: RoundedRectangle(cornerRadius: 27, style: .continuous), interactive: true)
            .glassID("field", in: glass)
            .accessibilityLabel("Ask BetesBot").accessibilityIdentifier("assistantQuery")
    }

    private var sendButton: some View {
        let ready = !model.chatDraft.trimmed.isEmpty && !model.chatBusy
        return Button(action: send) {
            Image(systemName: "arrow.up").font(.system(size: 19, weight: .bold))
                .foregroundStyle(ready ? Color(rgb: 0x111111) : Paint.dim)
                .frame(width: 54, height: 54)
        }
        .buttonStyle(MorphGlassStyle(rest: 27, pressed: 17, tint: ready ? Color(rgb: 0xEEEEEE) : nil))
        .disabled(!ready)
        .glassID("action", in: glass)
        .accessibilityLabel("Send question").accessibilityIdentifier("sendQuestion")
    }

    // MARK: Actions

    private func select(_ tab: AppTab) {
        model.quickAdd = false
        model.tab = tab
    }

    private func send() {
        let text = model.chatDraft.trimmed
        guard !text.isEmpty, !model.chatBusy else { return }
        typing = false
        model.chatDraft = ""
        model.chatOutbox = text
    }
}
