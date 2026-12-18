import Foundation

struct LibreGraph: Decodable {
    private let connection: Connection
    private let graphData: [Measurement]

    func snapshot(for patient: UUID) throws -> LibreSnapshot {
        guard UUID(libreID: connection.patientId) == patient else { throw LibreClientError.noAccess }
        // Never substitute a graph point for a missing, stale or flagged current value.
        return LibreSnapshot(latest: connection.current?.sample, history: graphData.compactMap(\.sample))
    }

    private struct Connection: Decodable {
        let patientId: String
        let current: Measurement?

        private enum Key: CodingKey { case patientId, glucoseMeasurement, glucoseItem }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: Key.self)
            patientId = try values.decode(String.self, forKey: .patientId)
            current = try values.decodeIfPresent(Measurement.self, forKey: .glucoseMeasurement)
                ?? values.decodeIfPresent(Measurement.self, forKey: .glucoseItem)
        }
    }

    private struct Measurement: Decodable {
        let sample: LibreSample?

        private enum Key: String, CodingKey {
            case factoryTime = "FactoryTimestamp"
            case mg = "ValueInMgPerDl"
            case value = "Value"
            case units = "GlucoseUnits"
            case trend = "TrendArrow"
            case isHigh, isLow
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: Key.self)
            // HI/LO may carry a clamped number. A missing flag is not an all-clear.
            guard try !values.decode(Bool.self, forKey: .isHigh),
                  try !values.decode(Bool.self, forKey: .isLow) else {
                sample = nil
                return
            }
            let stamp = try values.decode(String.self, forKey: .factoryTime)
            guard let time = LibreGraph.factoryTime(stamp) else { throw LibreClientError.invalidResponse }
            let mmol: Double
            if values.contains(.mg) {
                mmol = try Self.convert(values.decode(Double.self, forKey: .mg))
            } else {
                let value = try values.decode(Double.self, forKey: .value)
                switch try values.decode(Int.self, forKey: .units) {
                case 0 where (2.2...27.8).contains(value): mmol = value
                case 1: mmol = try Self.convert(value)
                default: throw LibreClientError.invalidResponse
                }
            }
            let arrow = try values.decodeIfPresent(Int.self, forKey: .trend)
            sample = LibreSample(time: time, mmol: mmol, trend: arrow.flatMap { (1...5).contains($0) ? $0 : nil })
        }

        private static func convert(_ mg: Double) throws -> Double {
            guard (40...500).contains(mg) else { throw LibreClientError.invalidResponse }
            return mg / 18
        }
    }

    // FactoryTimestamp is UTC. Timestamp is a local wall clock without a reliable
    // zone or DST disambiguation. Never use it, device preferences or arrival time.
    private static func factoryTime(_ string: String) -> Date? {
        var date: DateComponents
        if let m = string.wholeMatch(of: #/([0-9]{1,2})/([0-9]{1,2})/([0-9]{4}) ([0-9]{1,2}):([0-9]{2}):([0-9]{2}) (AM|PM)/#) {
            guard let hour = Int(m.4), (1...12).contains(hour) else { return nil }
            date = DateComponents(year: Int(m.3), month: Int(m.1), day: Int(m.2),
                                  hour: hour % 12 + (m.7 == "PM" ? 12 : 0), minute: Int(m.5), second: Int(m.6))
        } else if let m = string.wholeMatch(of: #/([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\.([0-9]{3}))?Z?/#) {
            date = DateComponents(year: Int(m.1), month: Int(m.2), day: Int(m.3), hour: Int(m.4),
                                  minute: Int(m.5), second: Int(m.6))
            date.nanosecond = (m.7.flatMap { Int($0) } ?? 0) * 1_000_000
        } else {
            return nil
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard date.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: date)
    }
}
