import Foundation
import Security
import os

/// Ablage der Jira-Tokens, je Domain ein Eintrag (status-display#65).
public protocol JiraTokenStore {
    /// nil, wenn es keinen Eintrag gibt oder er nicht lesbar ist (z. B. Zugriff verweigert).
    func token(for domain: String) -> String?
    func setToken(_ token: String, for domain: String) throws
    func deleteToken(for domain: String)
}

/// Schlüsselbund des Benutzers (klassischer Login-Schlüsselbund, Generic Password).
/// Bewusst ohne `kSecUseDataProtectionKeychain`: die App ist ad hoc signiert, ohne Team-ID und
/// ohne Entitlements, damit schlägt der Data-Protection-Schlüsselbund mit -34018 fehl.
public struct KeychainJiraTokenStore: JiraTokenStore {
    public struct KeychainError: Error { public let status: OSStatus }

    private let service: String

    public init(service: String = "com.fhuber.status-display.jira") {
        self.service = service
    }

    private func query(_ domain: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: domain]
    }

    public func token(for domain: String) -> String? {
        var q = query(domain)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func setToken(_ token: String, for domain: String) throws {
        let data = Data(token.utf8)
        let status = SecItemUpdate(query(domain) as CFDictionary,
                                   [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw KeychainError(status: status) }
        var add = query(domain)
        add[kSecValueData as String] = data
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
    }

    public func deleteToken(for domain: String) {
        let status = SecItemDelete(query(domain) as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            Logger(subsystem: "com.fhuber.status-display", category: "jira-token")
                .error("Jira-Token löschen fehlgeschlagen, OSStatus \(status)")
        }
    }
}

/// Nur für Tests: hält die Tokens im Speicher und zählt die Schreibzugriffe.
public final class InMemoryJiraTokenStore: JiraTokenStore {
    public var tokens: [String: String]
    public var failWrites = false
    public private(set) var writeCount = 0
    public private(set) var readCount = 0

    public init(tokens: [String: String] = [:]) { self.tokens = tokens }

    public func token(for domain: String) -> String? { readCount += 1; return tokens[domain] }

    public func setToken(_ token: String, for domain: String) throws {
        if failWrites { throw KeychainJiraTokenStore.KeychainError(status: errSecInteractionNotAllowed) }
        writeCount += 1
        tokens[domain] = token
    }

    public func deleteToken(for domain: String) { tokens[domain] = nil }
}
