import Foundation
import Security
import CryptoKit

/// Sauvegarde automatique dans le Trousseau iCloud (éléments synchronisables) : aucun réglage à faire, aucune entitlement iCloud.
/// Le Trousseau n'est pas effacé quand l'app est désinstallée : après réinstallation (même identifiant Apple et même identifiant
/// d'app), les données peuvent être restaurées. Les données sont compressées puis découpées en petits éléments.
enum CloudKeychain {
    private static let service = "com.lahbib.mgehstracker.cloudbackup"
    private static let chunkSize = 16 * 1024
    private static let maxBytes = 3 * 1024 * 1024

    struct Meta: Codable, Equatable {
        var count: Int
        var bytes: Int
        var date: Date
        var sha: String
    }

    // MARK: API

    /// Enregistre un instantané (JSON de l'app). Retourne false en cas d'échec ou de taille excessive.
    @discardableResult
    static func save(_ raw: Data) -> Bool {
        guard let packed = try? (raw as NSData).compressed(using: .lzfse) as Data, packed.count <= maxBytes else { return false }
        let sha = SHA256.hash(data: packed).map { String(format: "%02x", $0) }.joined()
        if let m = meta(), m.sha == sha { return true }          // rien n'a changé
        let chunks = stride(from: 0, to: packed.count, by: chunkSize).map { packed.subdata(in: $0..<min($0 + chunkSize, packed.count)) }
        for (i, c) in chunks.enumerated() {
            guard set(account: "chunk-\(i)", data: c) else { return false }
        }
        var extra = chunks.count
        while delete(account: "chunk-\(extra)") { extra += 1 }   // supprime les éléments en trop d'une ancienne sauvegarde plus grosse
        let m = Meta(count: chunks.count, bytes: packed.count, date: Date(), sha: sha)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        guard let md = try? enc.encode(m) else { return false }
        return set(account: "meta", data: md)
    }

    static func meta() -> Meta? {
        guard let d = get(account: "meta") else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(Meta.self, from: d)
    }

    /// Dernier instantané (JSON de l'app) et sa date.
    static func load() -> (Data, Date)? {
        guard let m = meta() else { return nil }
        var packed = Data()
        for i in 0..<m.count {
            guard let c = get(account: "chunk-\(i)") else { return nil }
            packed.append(c)
        }
        guard SHA256.hash(data: packed).map({ String(format: "%02x", $0) }).joined() == m.sha,
              let raw = try? (packed as NSData).decompressed(using: .lzfse) as Data else { return nil }
        return (raw, m.date)
    }

    // MARK: Trousseau

    private static func base(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private static func set(account: String, data: Data) -> Bool {
        _ = delete(account: account)
        var q = base(account)
        q[kSecValueData as String] = data
        q[kSecAttrSynchronizable as String] = true
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    private static func get(account: String) -> Data? {
        var q = base(account)
        q[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    @discardableResult
    private static func delete(account: String) -> Bool {
        var q = base(account)
        q[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        return SecItemDelete(q as CFDictionary) == errSecSuccess
    }

    // MARK: Signet du dossier de sauvegarde (non synchronisé) : survit à la désinstallation

    static func saveBookmark(_ d: Data) {
        var q = base("folder-bookmark")
        SecItemDelete(q as CFDictionary)
        q[kSecValueData as String] = d
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func loadBookmark() -> Data? {
        var q = base("folder-bookmark")
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    static func deleteBookmark() {
        SecItemDelete(base("folder-bookmark") as CFDictionary)
    }
}
