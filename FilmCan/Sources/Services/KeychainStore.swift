import Foundation
import Security

/// What reading a secret gave. "Refused" is not "nothing saved": the app must say it, or
/// it would send without the token and leave the user looking at an empty field.
enum SecretRead: Equatable {
    case value(String)
    case empty
    case refused(OSStatus)
}

/// Where the secrets live. The app uses the keychain; a test gives its own.
protocol SecretStore {
    func read(_ account: String) -> SecretRead
    @discardableResult func set(_ value: String, for account: String) -> Bool
    func delete(_ account: String)
}

extension SecretStore {
    func get(_ account: String) -> String? {
        if case .value(let value) = read(account) { return value }
        return nil
    }
}

struct KeychainStore: SecretStore {
    let service: String

    /// `com.filmcan.app` for the app itself. A test build with another bundle id gets its
    /// own items, so it can neither read nor replace the user's saved token.
    static let appService = Bundle.main.bundleIdentifier ?? "com.filmcan.app"

    init(service: String = KeychainStore.appService) { self.service = service }

    @discardableResult
    func set(_ value: String, for account: String) -> Bool {
        let data = Data(value.utf8)
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)   // ok if errSecItemNotFound
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(add as CFDictionary, nil)
        if status != errSecSuccess {
            DebugLog.warn("Keychain set failed for \(account): OSStatus \(status)")
        }
        return status == errSecSuccess
    }

    func read(_ account: String) -> SecretRead {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return .empty }
        guard status == errSecSuccess else {
            DebugLog.warn("Keychain read refused for \(account): OSStatus \(status)")
            return .refused(status)
        }
        guard let data = item as? Data, let s = String(data: data, encoding: .utf8) else { return .empty }
        return .value(s)
    }

    func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
