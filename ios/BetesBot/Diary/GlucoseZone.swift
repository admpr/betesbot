import SwiftUI

enum GlucoseZone: String {
    case below, within, above

    init(_ reading: Double, range: ClosedRange<Double>) {
        self = reading < range.lowerBound ? .below : reading > range.upperBound ? .above : .within
    }

    var title: String {
        switch self {
        case .below: "Below range"
        case .within: "In range"
        case .above: "Above range"
        }
    }

    var ink: Color {
        switch self {
        case .below: Paint.violet
        case .within: Paint.green
        case .above: Paint.orange
        }
    }

    var wash: Color {
        switch self {
        case .below: Paint.lilac
        case .within: Paint.mint
        case .above: Paint.apricot
        }
    }

    var symbol: String {
        switch self {
        case .below: "arrow.down.to.line"
        case .within: "equal"
        case .above: "arrow.up.to.line"
        }
    }
}

extension Diary {
    /// Display only. The fictional range review and private color preference are independent.
    var chartRange: ClosedRange<Double>? { demoDay == nil ? displayRange : reviewRange }

    func zone(for reading: Reading) -> GlucoseZone? {
        chartRange.map { GlucoseZone(reading.mmol, range: $0) }
    }
}

struct ZoneLabel: View {
    let zone: GlucoseZone

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: zone.symbol).font(.caption2.weight(.bold)).accessibilityHidden(true)
            Text(zone.title).font(.rounded(.caption, .bold))
        }
        .foregroundStyle(zone.ink)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(zone.wash, in: Capsule())
    }
}
