import Foundation
import Security

public protocol TokenStoring: Sendable {
    func token(forServerId serverId: String) -> String?
    func save(token: String, forServerId serverId: String)
    func removeToken(forServerId serverId: String)
    func saveGroupSecret(_ secret: String, forGroupId groupId: String)
    func loadGroupSecret(forGroupId groupId: String) -> String?
    func deleteGroupSecret(forGroupId groupId: String)
}

public extension TokenStoring {
    func saveGroupSecret(_ secret: String, forGroupId groupId: String) {
        save(token: secret, forServerId: "group_secret:\(groupId)")
    }

    func loadGroupSecret(forGroupId groupId: String) -> String? {
        token(forServerId: "group_secret:\(groupId)")
    }

    func deleteGroupSecret(forGroupId groupId: String) {
        removeToken(forServerId: "group_secret:\(groupId)")
    }
}

public final class KeychainTokenStore: TokenStoring {
    private let service: String
    private let groupSecretService: String

    public init(
        service: String = "dev.yuler.ear.mirror.token",
        groupSecretService: String = "dev.yuler.ear.group.secret"
    ) {
        self.service = service
        self.groupSecretService = groupSecretService
    }

    public func token(forServerId serverId: String) -> String? {
        loadItem(service: service, account: serverId)
    }

    public func save(token: String, forServerId serverId: String) {
        saveItem(value: token, service: service, account: serverId)
    }

    public func removeToken(forServerId serverId: String) {
        deleteItem(service: service, account: serverId)
    }

    public func saveGroupSecret(_ secret: String, forGroupId groupId: String) {
        saveItem(value: secret, service: groupSecretService, account: groupId)
    }

    public func loadGroupSecret(forGroupId groupId: String) -> String? {
        loadItem(service: groupSecretService, account: groupId)
    }

    public func deleteGroupSecret(forGroupId groupId: String) {
        deleteItem(service: groupSecretService, account: groupId)
    }

    private func loadItem(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func saveItem(value: String, service: String, account: String) {
        guard let data = value.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery.merge(attributes) { _, new in new }
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }

    private func deleteItem(service: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

public final class InMemoryTokenStore: TokenStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [String: String] = [:]
    private var groupSecrets: [String: String] = [:]

    public init() {}

    public func token(forServerId serverId: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return tokens[serverId]
    }

    public func save(token: String, forServerId serverId: String) {
        lock.lock()
        defer { lock.unlock() }
        tokens[serverId] = token
    }

    public func removeToken(forServerId serverId: String) {
        lock.lock()
        defer { lock.unlock() }
        tokens.removeValue(forKey: serverId)
    }

    public func saveGroupSecret(_ secret: String, forGroupId groupId: String) {
        lock.lock()
        defer { lock.unlock() }
        groupSecrets[groupId] = secret
    }

    public func loadGroupSecret(forGroupId groupId: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return groupSecrets[groupId]
    }

    public func deleteGroupSecret(forGroupId groupId: String) {
        lock.lock()
        defer { lock.unlock() }
        groupSecrets.removeValue(forKey: groupId)
    }
}
