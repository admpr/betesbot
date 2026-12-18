import SwiftUI

private extension BreakfastReview.Decision {
    var symbol: String {
        switch self {
        case .wait: "hourglass"
        case .ask: "text.bubble.fill"
        case .include: "checkmark"
        case .exclude: "minus"
        case .revise, .unchanged: "arrow.triangle.2.circlepath"
        }
    }

    var tint: Color {
        switch self {
        case .wait, .unchanged: Paint.dim
        case .ask: Paint.tint
        case .include, .revise: Paint.green
        case .exclude: Paint.orange
        }
    }

    var fill: Color {
        switch self {
        case .wait, .unchanged: Paint.inset
        case .ask: Paint.sky
        case .include, .revise: Paint.mint
        case .exclude: Paint.apricot
        }
    }
}

struct ReviewHistoryScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let events = model.diary.watch?.reviews ?? []
        SheetBody {
            VStack(alignment: .leading, spacing: 9) {
                Text("How the answer evolved").font(.rounded(.title, .bold)).tracking(-0.65)
                Text(model.diary.watchDescription).font(.subheadline).foregroundStyle(Paint.dim)
            }.padding(.horizontal, 2)
            if events.isEmpty {
                ContentUnavailableView("No changes yet", systemImage: "clock.arrow.circlepath",
                                       description: Text("Relevant imports and corrections will appear here."))
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(events) { event in
                        let latest = event.id == events.first?.id
                        let last = event.id == events.last?.id
                        HStack(alignment: .top, spacing: 14) {
                            VStack(spacing: 5) {
                                Image(systemName: event.decision.symbol)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(event.decision.tint).frame(width: 37, height: 37)
                                    .background(event.decision.fill, in: Circle())
                                if !last { Capsule().fill(Paint.line).frame(width: 2) }
                            }
                            .padding(.bottom, 5)
                            .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 7) {
                                if latest {
                                    Text("Latest review").font(.rounded(.caption, .bold)).foregroundStyle(Paint.tint)
                                }
                                Text(event.decision.title).font(.rounded(.headline, .bold))
                                Text(event.trigger).font(.rounded(.subheadline, .semibold))
                                Text(event.explanation).font(.subheadline).foregroundStyle(Paint.dim)
                                    .fixedSize(horizontal: false, vertical: true)
                                if !model.isDemo {
                                    Text("\(event.date.shortDay) · \(event.date.clock)")
                                        .font(.footnote).foregroundStyle(Paint.dim)
                                }
                            }.padding(.bottom, last ? 0 : 25)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                }.surface()
            }
            Footnote("BetesBot checks the records on this iPhone. The last 12 changes to this question appear here. Repeated imports don’t add a review.", icon: "lock")
        }
        .sheetTitle("Review history")
    }
}
