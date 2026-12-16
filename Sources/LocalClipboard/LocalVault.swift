import CryptoKit
import Foundation
import Security
import ClipboardCore

/// The login keychain is OS managed. Do not silently use a duplicate key or a
/// user defaults / filesystem fallback if the item's access has changed.
struct KeychainVault {
    let service: String
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "aes-gcm-v1",
         kSecUseDataProtectionKeychain as String: false]
    }
    func load() throws -> Data? {
        var request = query
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        request[kSecReturnData as String] = true

        var item: CFTypeRef?
        let status = withoutPrompts { SecItemCopyMatching(request as CFDictionary, &item) }
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        guard let bytes = item as? Data, bytes.count == 32 else { throw VaultFailure.invalidKey }
        return bytes
    }
    #if DEBUG
    func removeTestItem() {
        guard service.contains(".vault-check.") else { return }
        _ = withoutPrompts { SecItemDelete(query as CFDictionary) }
    }
    #endif

    // File-based (login) keychain for local ad-hoc builds; ignore access requiring user
    // authentication rather than broadening the item's ACL or secretly using another vault.
    private func withoutPrompts(_ operation: () -> OSStatus) -> OSStatus {
        var wasAllowed = DarwinBoolean(true)
        let before = SecKeychainGetUserInteractionAllowed(&wasAllowed)
        guard before == errSecSuccess else { return before }
        let status = SecKeychainSetUserInteractionAllowed(false)
        guard status == errSecSuccess else { return status }
        defer { _ = SecKeychainSetUserInteractionAllowed(wasAllowed.boolValue) }
        return operation()
    }

    func save(_ bytes: Data) throws {
        guard bytes.count == 32 else { throw VaultFailure.invalidKey }
        var attributes = query
        attributes[kSecValueData as String] = bytes
        let status = withoutPrompts { SecItemAdd(attributes as CFDictionary, nil) }
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
}

struct HistoryFile {
    let url: URL
    func load() throws -> Data? {
        do {
            let resource = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
            guard resource.isRegularFile == true, resource.isSymbolicLink == false,
                  let size = resource.fileSize, size > 0, size <= EncryptedHistoryStore.maxBlobSize else {
                throw VaultFailure.size
            }
            let stream = try FileHandle(forReadingFrom: url)
            defer { try? stream.close() }
            guard let data = try stream.read(upToCount: EncryptedHistoryStore.maxBlobSize + 1),
                  data.count == size else { throw VaultFailure.size }
            return data
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) {
            return nil
        }
    }

    func save(_ ciphertext: Data) throws {
        guard ciphertext.count <= EncryptedHistoryStore.maxBlobSize else { throw VaultFailure.size }
        let files = FileManager.default
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        try ciphertext.write(to: url, options: .atomic)
    }

    static func make() -> EncryptedHistoryStore? {
        guard let id = Bundle.main.bundleIdentifier,
              let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let file = Self(url: appSupport.appendingPathComponent("AlphaKopia", isDirectory: true)
            .appendingPathComponent("history.v1.aesgcm"))
        let vault = KeychainVault(service: id + ".encrypted-clipboard-history")
        let lock = ExclusiveVaultLock(directory: file.url.deletingLastPathComponent())
        return EncryptedHistoryStore(loadBlob: file.load, saveBlob: file.save, loadKey: vault.load, saveKey: vault.save,
                                     withExclusiveAccess: lock.withLock)
    }
}
