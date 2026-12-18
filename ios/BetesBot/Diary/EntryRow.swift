import SwiftUI

extension Details {
    var symbol: String {
        switch self {
        case .meal: "fork.knife"
        case .workout: "dumbbell.fill"
        case .injection: "syringe.fill"
        case .glucose: "drop.fill"
        case .dailyTotal: "sum"
        }
    }

    var color: Color {
        switch self {
        case .meal, .dailyTotal: Paint.orange
        case .workout: Paint.green
        case .injection: Paint.violet
        case .glucose: Paint.tint
        }
    }

    var fill: Color {
        switch self {
        case .meal, .dailyTotal: Paint.apricot
        case .workout: Paint.mint
        case .injection: Paint.lilac
        case .glucose: Paint.sky
        }
    }

    var amount: String {
        switch self {
        case .meal(let meal): meal.carbs.map { "\($0.compact) g carbs" } ?? "Carbs unconfirmed"
        case .dailyTotal(let grams): "\(grams.compact) g carbs"
        case .workout(let workout): "\(workout.minutes) min"
        case .injection(let injection): "\(injection.units.compact) \(injection.units == 1 ? "unit" : "units")"
        case .glucose(let value): "\(value.oneDecimal) mmol/L"
        }
    }
}

struct EntryRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    let entry: Entry
    var showsSource = true
    var compact = false

    var body: some View {
        Button { model.open(.record(entry.id)) } label: {
            HStack(spacing: 12) {
                if entry.meal?.hasDemoPhoto == true {
                    Image("Oats").resizable().scaledToFill().frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .accessibilityHidden(true)
                } else {
                    TileIcon(symbol: entry.details.symbol, color: entry.details.color, background: entry.details.fill, size: 48)
                }
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(entry.details.title).font(.rounded(.body, .bold)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if !type.isAccessibilitySize { entryTime }
                    }
                    Text(showsSource ? entry.details.amount + " · " + source : entry.details.amount)
                        .font(.subheadline)
                        .foregroundStyle(Paint.dim)
                        .fixedSize(horizontal: false, vertical: true)
                    if type.isAccessibilitySize { entryTime }
                }
            }
            .padding(.vertical, compact ? 9 : 12)
            .contentShape(.rect)
        }
        .buttonStyle(TouchStyle())
        .accessibilityValue(showsSource ? "" : source)
        .accessibilityIdentifier("entry.\(entry.id)")
    }

    @ViewBuilder private var entryTime: some View {
        if case .dailyTotal = entry.details {
            Text("All day").font(.caption.weight(.medium)).foregroundStyle(Paint.dim)
        } else {
            let time = entry.meal?.timing == .unknown ? "Time unknown" :
                entry.meal?.timing == .recorded ? "Saved \(entry.time.clock)" : entry.time.clock
            Text(time).font(.rounded(.footnote, .medium)).monospacedDigit().foregroundStyle(Paint.dim)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var source: String {
        if let sourceID = entry.meal?.nutritionID, let linked = model.diary.entry(sourceID) {
            return linked.source.name
        }
        return entry.source.name
    }
}
