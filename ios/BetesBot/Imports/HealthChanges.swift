import Foundation

struct HealthReference: Codable, Equatable, Sendable {
    let sampleID: String
    let identity: Data
}

struct HealthCursor: Codable, Equatable, Sendable {
    let start: Date
    var workouts: Data?
    var carbs: Data?
}

struct HealthLink: Codable, Equatable {
    let id: UUID
    var cursor: HealthCursor
}

struct HealthChanges: Sendable {
    let records: HealthImport
    var deleted: Set<String> = []
    let next: HealthCursor

    var batch: ImportBatch { .health(records) }
}

protocol HealthSource: Sendable {
    var available: Bool { get }
    func changes(since cursor: HealthCursor, until end: Date, authorize: Bool) async throws -> HealthChanges
}

extension Diary {
    /// Apply both types and their cursors in the same diary write. Health may
    /// replace a workout, changing its sample UUID but keeping its sync ID.
    mutating func syncHealth(_ page: HealthChanges, linkID: UUID) {
        guard demoDay == nil, healthLink?.id == linkID, healthLink?.cursor.start == page.next.start else { return }
        let incoming = page.batch.entries
        var samples = [String: Int]()
        var identities = [Data: Int]()
        for (index, item) in entries.enumerated() where item.source.isHealth {
            samples[item.healthReference?.sampleID ?? item.id] = index
            if let ref = item.healthReference { identities[ref.identity] = index }
        }
        let linked = Set(entries.compactMap { $0.meal?.nutritionID })
        for var item in incoming where !page.deleted.contains(item.id) {
            let ref = item.healthReference
            if let i = samples[item.id] ?? ref.flatMap({ identities[$0.identity] }) {
                // A manual correction belongs to the user. Advance its source
                // reference without changing the saved correction or its history.
                let saved = entries[i]
                if saved.history.isEmpty {
                    item.id = saved.id
                    entries[i] = item
                } else {
                    entries[i].healthReference = ref
                }
            } else {
                samples[item.id] = entries.count
                if let ref { identities[ref.identity] = entries.count }
                entries.append(item)
            }
        }
        // Only explicit Health deletions can remove untouched imports. An empty
        // result may reflect the user's privacy settings. Preserve linked meals.
        if !page.deleted.isEmpty {
            entries.removeAll { item in
                item.source.isHealth && item.history.isEmpty && !linked.contains(item.id)
                    && item.original.time >= page.next.start
                    && page.deleted.contains(item.healthReference?.sampleID ?? item.id)
            }
        }
        healthLink?.cursor = page.next
    }
}
