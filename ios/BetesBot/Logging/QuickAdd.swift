import SwiftUI

/// The kinds of entry that the quick add card creates directly.
enum AddAction: String, CaseIterable, Identifiable {
    case injection, meal, workout, glucose
    var id: String { rawValue }

    var title: String {
        switch self {
        case .injection: "Add injection"
        case .meal: "Add meal"
        case .workout: "Add workout"
        case .glucose: "Add glucose"
        }
    }

    var symbol: String {
        switch self {
        case .injection: "syringe.fill"
        case .meal: "fork.knife"
        case .workout: "dumbbell.fill"
        case .glucose: "drop.fill"
        }
    }

    @ViewBuilder var icon: some View {
        if self == .glucose {
            CandyBar().frame(width: 28, height: 28)
        } else {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold))
        }
    }

    var color: Color {
        switch self {
        case .injection: Color(rgb: 0xA77BF5)
        case .meal: Color(rgb: 0xF5A04A)
        case .workout: Color(rgb: 0x3CCB9F)
        case .glucose: Color(rgb: 0xF2606F)
        }
    }

    var page: Page {
        switch self {
        case .injection: .edit(.injection, nil)
        case .meal: .meal(nil)
        case .workout: .edit(.workout, nil)
        case .glucose: .edit(.glucose, nil)
        }
    }

    /// The identifiers of the options in the add sheet, so UI tests keep their names.
    var testID: String {
        switch self {
        case .injection: "addInsulin"
        case .meal: "addMeal"
        case .workout: "addWorkout"
        case .glucose: "addGlucose"
        }
    }
}

/// The quick add card: four colored circles, one for each kind of entry. Each opens its editor directly.
/// `GlassTabBar` draws it in the glass shape of the add button, so the button morphs into the card.
struct QuickAddCard: View {
    @Environment(AppModel.self) private var model
    static let side: CGFloat = 188
    static let radius: CGFloat = 36
    /// The space around the circles and between them.
    private let gap: CGFloat = 7

    var body: some View {
        let actions = AddAction.allCases
        Grid(horizontalSpacing: gap, verticalSpacing: gap) {
            GridRow { corner(actions[0], .topLeading); corner(actions[1], .topTrailing) }
            GridRow { corner(actions[2], .bottomLeading); corner(actions[3], .bottomTrailing) }
        }
        .padding(gap)
        .frame(width: Self.side, height: Self.side)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { model.quickAdd = false }
        .sensoryFeedback(.impact(weight: .light), trigger: model.quickAdd)
    }

    /// The button shape. Its outer corner is concentric with the card: card radius minus the gap.
    /// The corners that face the center are small, so the four buttons read as one square.
    private func shape(for corner: Alignment) -> UnevenRoundedRectangle {
        let outer = Self.radius - gap
        let inner: CGFloat = 12
        return UnevenRoundedRectangle(
            topLeadingRadius: corner == .topLeading ? outer : inner,
            bottomLeadingRadius: corner == .bottomLeading ? outer : inner,
            bottomTrailingRadius: corner == .bottomTrailing ? outer : inner,
            topTrailingRadius: corner == .topTrailing ? outer : inner,
            style: .continuous)
    }

    private func corner(_ action: AddAction, _ alignment: Alignment) -> some View {
        Button {
            model.quickAdd = false
            model.open(action.page)
        } label: {
            action.icon
                .foregroundStyle(Color(rgb: 0x111111))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(action.color, in: shape(for: alignment))
                .contentShape(shape(for: alignment))
        }
        .buttonStyle(TouchStyle())
        .accessibilityLabel(action.title).accessibilityIdentifier(action.testID)
    }
}

/// Dims the page while the quick add card is open. A tap closes the card.
struct QuickAddBackdrop: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Color.black.opacity(model.quickAdd ? 0.35 : 0)
            .ignoresSafeArea()
            .contentShape(.rect)
            .onTapGesture { model.quickAdd = false }
            .allowsHitTesting(model.quickAdd)
            .accessibilityHidden(true)
            .animation(Motion.effects, value: model.quickAdd)
    }
}

/// A chocolate bar icon for glucose: a tilted bar of six squares. SF Symbols has no candy bar.
struct CandyBar: View {
    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width * 0.62
            let height = proxy.size.height
            let gap = width * 0.1
            let piece = (width - gap) / 2
            let row = (height - 2 * gap) / 3
            Path { path in
                for column in 0..<2 {
                    for line in 0..<3 {
                        let rect = CGRect(x: CGFloat(column) * (piece + gap), y: CGFloat(line) * (row + gap),
                                          width: piece, height: row)
                        path.addRoundedRect(in: rect, cornerSize: CGSize(width: piece * 0.22, height: piece * 0.22))
                    }
                }
            }
            .fill(.foreground)
            .frame(width: width, height: height)
            .rotationEffect(.degrees(-28))
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }
}
