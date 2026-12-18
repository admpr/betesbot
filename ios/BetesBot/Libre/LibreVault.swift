import Foundation
import Security

struct LibreAuthorization: Codable, Equatable, Sendable {
    let session: LibreSession
    let patientID: String
}

protocol LibreVault: Sendable {
    func store(_ access: LibreAuthorization, for key: UUID) async throws
    func read(_ key: UUID) async throws -> LibreAuthorization?
    func delete(_ key: UUID) async throws
}

/// Security calls can block. Keep them off the main actor. Each confirmed
/// profile gets a new random key so an old cleanup cannot remove a new login.
actor LibreKeychain: LibreVault {
    enum Failure: Error { case keychain }

    private func query(_ key: UUID) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: "fit.betesbot.app.libre-follower",
         kSecAttrAccount: key.uuidString,
         kSecAttrSynchronizable: false]
    }

    func store(_ access: LibreAuthorization, for key: UUID) throws {
        var item = query(key)
        item[kSecValueData] = try JSONEncoder().encode(access)
        item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw Failure.keychain }
    }

    func read(_ key: UUID) throws -> LibreAuthorization? {
        var item = query(key)
        item[kSecMatchLimit] = kSecMatchLimitOne
        item[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(item as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure.keychain }
        return try JSONDecoder().decode(LibreAuthorization.self, from: data)
    }

    func delete(_ key: UUID) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain }
    }
}
