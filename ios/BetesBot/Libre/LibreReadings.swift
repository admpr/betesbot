import CryptoKit
import Foundation

/// A random Keychain reference, plus a one-way check against accidentally mixing
/// two people's readings on reconnect. No Abbott IDs or account names in the diary.
struct LibreLink: Codable, Equatable, Sendable {
    private let owner: Data
    var key: UUID?

    init(patientID: String, key: UUID) {
        owner = Self.digest(patientID)
        self.key = key
    }

    func matches(_ patientID: String) -> Bool {
        owner == Self.digest(patientID)
    }

    private static func digest(_ id: String) -> Data {
        Data(SHA256.hash(data: Data("BetesBot.LibreLinkUp:\(id.lowercased())".utf8)))
    }
}

extension Diary {
    var linkedKey: UUID? { demoDay == nil ? libreLink?.key : nil }

    /// Keep a profile lock only if its records remain. Disconnect must not
    /// turn a different person's data into a continuation of this trace.
    mutating func unlinkLibre() {
        if sensor.contains(where: { $0.source == .libreLinkUp }) {
            libreLink?.key = nil
        } else {
            libreLink = nil
        }
    }

    /// Repeated graph windows overlap. Keep conflicting values at one instant
    /// so the existing chart and comparison rules can exclude the ambiguity.
    mutating func accept(_ additions: LibreReadings, key: UUID) {
        guard linkedKey == key, let first = additions.samples.first else { return }
        let existing = Set(sensor.reversed().prefix(while: { $0.time >= first.time }).map(\.id))
        let new = additions.samples.filter { !existing.contains($0.id) }
        guard let start = new.first else { return }
        let inOrder = sensor.last.map { Reading.ordered($0, start) } ?? true
        sensor.append(contentsOf: new)
        if !inOrder { sensor.sort(by: Reading.ordered) }
    }
}

struct LibreReadings {
    let samples: [Reading]
    /// Only a current measurement from the service may supply the trend.
    /// The last point in a historical graph is never promoted to "current".
    let current: LibreSample?

    init(_ snapshot: LibreSnapshot, now: Date) throws {
        let earliest = now.addingTimeInterval(-24 * 3600)
        var seen = Set<String>()
        var unique: [Reading] = []
        for sample in snapshot.history + [snapshot.latest].compactMap({ $0 }) {
            guard sample.time <= now, sample.time >= earliest,
                  (2.2...27.8).contains(sample.mmol) else { continue }
            let key = "\(sample.time.timeIntervalSince1970.bitPattern):\(sample.mmol.bitPattern)"
            let id = "llu-" + Data(SHA256.hash(data: Data(key.utf8))).base64EncodedString()
            if seen.insert(id).inserted {
                unique.append(Reading(id: id, time: sample.time, mmol: sample.mmol, source: .libreLinkUp))
            }
        }
        samples = unique.sorted(by: Reading.ordered)
        if let latest = snapshot.latest {
            guard latest.time <= now, (2.2...27.8).contains(latest.mmol) else {
                throw LibreClientError.invalidResponse
            }
            current = latest.time == samples.last?.time &&
                !samples.contains(where: { $0.time == latest.time && $0.mmol != latest.mmol }) ? latest : nil
        } else {
            current = nil
        }
    }
}

enum LibreTrend: Int, CaseIterable {
    case fallingFast = 1, falling, steady, rising, risingFast

    var symbol: String {
        switch self {
        case .fallingFast: "arrow.down"
        case .falling: "arrow.down.right"
        case .steady: "arrow.right"
        case .rising: "arrow.up.right"
        case .risingFast: "arrow.up"
        }
    }

    var description: String {
        switch self {
        case .fallingFast: "Falling quickly"
        case .falling: "Falling"
        case .steady: "Steady"
        case .rising: "Rising"
        case .risingFast: "Rising quickly"
        }
    }
}
