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

    /// The bright kind color of the add card and the editors.
    var tint: Color {
        switch self {
        case .meal, .dailyTotal: Color(rgb: 0xF5A04A)
        case .workout: Color(rgb: 0x3CCB9F)
        case .injection: Color(rgb: 0xA77BF5)
        case .glucose: Color(rgb: 0xF2606F)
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
        .entryMenu(entry)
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

/// One diary entry on the day timeline: time, a node joined to the nodes above and below, then the details.
struct TimelineRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .footnote) private var timeWidth: CGFloat = 50
    let entry: Entry
    let isFirst: Bool
    let isLast: Bool
    var compact = false

    private let node: CGFloat = 40
    private var gap: CGFloat { compact ? 8 : 12 }

    var body: some View {
        if type.isAccessibilitySize {
            EntryRow(entry: entry, showsSource: false, compact: compact)
        } else {
            Button { model.open(.record(entry.id)) } label: {
                HStack(alignment: .top, spacing: 12) {
                    time
                        .frame(width: timeWidth, alignment: .leading)
                        .padding(.top, gap + 11)
                    connector
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.details.title).font(.rounded(.body, .bold))
                            .foregroundStyle(Paint.ink).fixedSize(horizontal: false, vertical: true)
                        Text(entry.details.amount).font(.subheadline).foregroundStyle(Paint.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, gap + 1).padding(.bottom, gap)
                    Spacer(minLength: 0)
                }
                // Lets the connector line fill the full row height.
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .contentShape(.rect)
            }
            .buttonStyle(TouchStyle())
            .accessibilityValue(source)
            .accessibilityIdentifier("entry.\(entry.id)")
            .entryMenu(entry)
        }
    }

    /// The node with a line to the previous entry above it and to the next entry below it.
    private var connector: some View {
        VStack(spacing: 0) {
            Rectangle().fill(isFirst ? .clear : Paint.line).frame(width: 2, height: gap)
            nodeIcon
            Rectangle().fill(isLast ? .clear : Paint.line).frame(width: 2).frame(maxHeight: .infinity)
        }
        .frame(width: node)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var nodeIcon: some View {
        if entry.meal?.hasDemoPhoto == true {
            Image("Oats").resizable().scaledToFill().frame(width: node, height: node).clipShape(Circle())
        } else {
            Image(systemName: entry.details.symbol)
                .font(.system(size: node * 0.42, weight: .semibold))
                .foregroundStyle(entry.details.color)
                .frame(width: node, height: node)
                .background(entry.details.fill, in: Circle())
        }
    }

    private var time: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(clock).font(.rounded(.footnote, .semibold)).monospacedDigit().foregroundStyle(Paint.ink)
            if let note {
                Text(note).font(.rounded(.caption2, .medium)).foregroundStyle(Paint.dim)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.8)
    }

    private var clock: String {
        if case .dailyTotal = entry.details { return "All day" }
        return entry.meal?.timing == .unknown ? "—" : entry.time.clock
    }

    /// Says when the time is not the time the meal was eaten.
    private var note: String? {
        switch entry.meal?.timing {
        case .recorded: "Saved"
        case .unknown: "Unknown"
        default: nil
        }
    }

    private var source: String {
        if let sourceID = entry.meal?.nutritionID, let linked = model.diary.entry(sourceID) {
            return linked.source.name
        }
        return entry.source.name
    }
}

/// The long press menu of a diary entry: open it, or delete an entry that the person added.
private struct EntryMenu: ViewModifier {
    @Environment(AppModel.self) private var model
    let entry: Entry
    @State private var deleting = false

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button("Open entry", systemImage: "doc.text") { model.open(.record(entry.id)) }
                if entry.canDelete {
                    Button("Delete entry", systemImage: "trash", role: .destructive) { deleting = true }
                }
            }
            .confirmationDialog("Delete \(entry.details.title)?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete entry", role: .destructive) { model.delete(entry.id) }
            } message: {
                Text("It will be removed from your diary on this iPhone.")
            }
    }
}

extension View {
    func entryMenu(_ entry: Entry) -> some View { modifier(EntryMenu(entry: entry)) }
}
