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

extension Reading {
    /// Keep a rounded value from appearing on the opposite side of the chosen limit.
    /// This also matters for mg/dL imports, which can have repeating decimals in mmol/L.
    func displayValue(in range: ClosedRange<Double>?) -> String {
        guard let range else { return mmol.oneDecimal }
        let exact = GlucoseZone(mmol, range: range)
        var scale = 10.0
        for digits in 1...4 {
            let rounded = (mmol * scale).rounded(.toNearestOrEven) / scale
            if GlucoseZone(rounded, range: range) == exact {
                return rounded.formatted(.number.precision(.fractionLength(digits)).grouping(.never))
            }
            scale *= 10
        }
        // A source can carry more precision than either user-entered limit.
        switch exact {
        case .below: return "<\(range.lowerBound.compact)"
        case .above: return ">\(range.upperBound.compact)"
        case .within: return mmol.compact
        }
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
