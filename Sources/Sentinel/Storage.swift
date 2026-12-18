import Foundation
import CryptoKit
import Security
import SentinelCore

enum Paths {
    static let support: URL = {
        let base = ProcessInfo.processInfo.environment["SENTINEL_DATA_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent(BuildEdition.dataFolder, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return base
    }()
    static var model: URL {
        if let override = ProcessInfo.processInfo.environment["SENTINEL_MODEL_PATH"] {
            return URL(fileURLWithPath: override)
        }
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("Models/gemma-4-E2B-it.litertlm"),
           FileManager.default.fileExists(atPath: bundled.path) { return bundled }
        return support.appendingPathComponent("Models/gemma-4-E2B-it.litertlm")
    }
}

enum SecureStore {
    static func read(_ account: String) throws -> Data? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: BuildEdition.keychainService, kSecAttrAccount as String: account,
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            throw SentinelError.message("Keychain access failed (\(status)). Allow Sentinel to use its saved key and try again.")
        }
        return item as? Data
    }
    static func write(_ data: Data, account: String) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: BuildEdition.keychainService, kSecAttrAccount as String: account]
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else {
                throw SentinelError.message("Could not save to Keychain. Your changes have not been saved.")
            }
        } else if status != errSecSuccess {
            throw SentinelError.message("Could not update Keychain (\(status)).")
        }
    }
}

final class LocalStore {
    private var key: SymmetricKey?
    private let recordsURL = Paths.support.appendingPathComponent("incidents.encrypted")
    private let settingsURL = Paths.support.appendingPathComponent("settings.json")
    func unlock() throws {
        if let data = try SecureStore.read("incident-key") { key = SymmetricKey(data: data) }
        else {
            let generated = SymmetricKey(size: .bits256)
            try SecureStore.write(generated.withUnsafeBytes { Data($0) }, account: "incident-key")
            key = generated
        }
    }
    func loadSettings() throws -> AppSettings {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return AppSettings() }
        return try JSONDecoder().decode(AppSettings.self, from: Data(contentsOf: settingsURL))
    }
    func saveSettings(_ settings: AppSettings) throws {
        try JSONEncoder().encode(settings).write(to: settingsURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: settingsURL.path)
    }
    func loadIncidents() throws -> [Incident] {
        guard FileManager.default.fileExists(atPath: recordsURL.path) else { return [] }
        guard let key else { throw SentinelError.message("The local history is locked.") }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: recordsURL))
        return try JSONDecoder().decode([Incident].self, from: AES.GCM.open(box, using: key))
    }
    func saveIncidents(_ incidents: [Incident]) throws {
        guard let key else { throw SentinelError.message("History could not be saved because Keychain is locked.") }
        let encrypted = try AES.GCM.seal(JSONEncoder().encode(incidents), using: key)
        guard let combined = encrypted.combined else { throw SentinelError.message("History encryption failed.") }
        try combined.write(to: recordsURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: recordsURL.path)
    }
}
