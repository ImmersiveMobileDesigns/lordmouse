import CryptoKit
import Foundation
import Security

/// Why screen memory can't be read or added to. What is there is never deleted because of it: only the person does that.
public enum RecallTrouble: Sendable, Equatable {
    /// The Keychain is locked, or somebody said no when macOS asked.
    case refused
    /// The key isn't there any more, or isn't the right one: what was saved can't be read again.
    case lost
    /// The file itself can't be read.
    case broken
}

/// Where the key to screen memory is kept: in the Keychain, for this Mac only, never in iCloud. Tests have one of their own.
struct RecallKeys: Sendable {
    enum Found: Equatable { case key(Data), none, refused }
    var read: @Sendable (String) -> Found
    var make: @Sendable (String, Data) -> Bool
    var drop: @Sendable (String) -> Void

    /// While LordMouse is being worked on it is only pretended: nothing touches the Keychain then, and nothing real is locked with it.
    static var standard: RecallKeys {
        #if DEBUG
        pretend()
        #else
        keychain
        #endif
    }

    static func pretend() -> RecallKeys {
        @Sendable func key(_ name: String) -> Data { Data(SHA256.hash(data: Data("pretend \(name)".utf8))) }
        return RecallKeys(read: { .key(key($0)) }, make: { _, _ in true }, drop: { _ in })
    }

    #if !DEBUG
    private static let keychain: RecallKeys = {
        let service = TestData.isCopy ? "app.lordmouse.mac.test.screen-memory" : "app.lordmouse.mac.screen-memory"
        @Sendable func query(_ name: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: name] }
        return RecallKeys(read: { name in
            var q = query(name), out: CFTypeRef?
            q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
            switch SecItemCopyMatching(q as CFDictionary, &out) {
            case errSecSuccess: return (out as? Data).map(Found.key) ?? .refused
            case errSecItemNotFound: return .none
            default: return .refused
            }
        }, make: { name, key in
            var add = query(name)
            add[kSecValueData as String] = key; add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly; add[kSecAttrSynchronizable as String] = false
            add[kSecAttrLabel as String] = "LordMouse screen memory"
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }, drop: { SecItemDelete(query($0) as CFDictionary) })
    }()
    #endif
}

/// One look at a window.
struct Seen: Equatable, Sendable {
    var at: Date, app: String, title: String, site: String?, text: String

    /// Locked with the key. When it was seen stays outside, so old ones can be deleted without the key, but it can't be changed.
    func sealed(_ key: SymmetricKey) -> Data? {
        let parts = [app, title, site ?? "", text].map { $0.replacingOccurrences(of: "\0", with: " ") }
        return try? AES.GCM.seal(Data(parts.joined(separator: "\0").utf8), using: key, authenticating: Self.stamp(at)).combined
    }
    init?(_ box: Data, at: Date, key: SymmetricKey) {
        guard let b = try? AES.GCM.SealedBox(combined: box), let d = try? AES.GCM.open(b, using: key, authenticating: Self.stamp(at)) else { return nil }
        let p = d.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        guard p.count == 4 else { return nil }
        self.init(at: at, app: p[0], title: p[1], site: p[2].isEmpty ? nil : p[2], text: p[3])
    }
    init(at: Date, app: String, title: String, site: String?, text: String) { self.at = at; self.app = app; self.title = title; self.site = site; self.text = text }
    private static func stamp(_ at: Date) -> Data { withUnsafeBytes(of: at.timeIntervalSince1970.bitPattern.littleEndian) { Data($0) } }
}
