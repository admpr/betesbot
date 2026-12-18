#if DEBUG
import Foundation

/// In-memory UI tests never call the network, read Keychain, or open real diaries.
extension LibreFeed {
    static func fixture() -> LibreFeed {
        LibreFeed(service: FixtureService(), vault: FixtureVault())
    }
}

private struct FixtureService: LibreService {
    func signIn(email: String, password: String) async throws -> LibreSession {
        guard email == "test@example.invalid", password == "sample" else {
            throw LibreClientError.credentials
        }
        return try LibreSession(region: .eu, token: "fixture", accountID: String(repeating: "0", count: 64),
                                expiresAt: .now.addingTimeInterval(3600))
    }

    func connections(session: LibreSession) async throws -> [LibreConnection] {
        [LibreConnection(id: "fictional", name: "Sample profile")]
    }

    func glucose(session: LibreSession, patientID: String) async throws -> LibreSnapshot {
        let delay = ProcessInfo.processInfo.arguments.contains("-delayed-fixture") ? 31 : 0
        let date = Date.now.offset(minutes: -delay)
        let points = (0...72).map { index -> LibreSample in
            let progress = Double(index) / 72
            let value = 5.7 + 2.45 * exp(-pow((progress - 0.41) * 7, 2)) + 0.35 * sin(progress * 14)
            return LibreSample(time: date.offset(minutes: (index - 72) * 5), mmol: value, trend: nil)
        }
        return LibreSnapshot(latest: LibreSample(time: date, mmol: 6.4, trend: 4), history: Array(points.dropLast()))
    }
}

actor FixtureVault: LibreVault {
    private var items: [UUID: LibreAuthorization] = [:]
    func store(_ access: LibreAuthorization, for key: UUID) { items[key] = access }
    func read(_ key: UUID) -> LibreAuthorization? { items[key] }
    func delete(_ key: UUID) { items[key] = nil }
}
#endif
