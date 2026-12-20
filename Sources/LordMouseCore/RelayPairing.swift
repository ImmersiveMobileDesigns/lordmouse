import Foundation
import Security

/// The pairing code, kept in the Keychain.
extension Relay {
    /// What came of reading it. A new code shuts out every paired phone, so one is made only when there really is none.
    enum Kept {
        case found(Pairing), missing
        /// Not now: the Keychain is locked, say. It may work in a moment.
        case unreadable
        /// The person, or macOS, said no. Asking again by itself would only bring macOS' question up again and again.
        case refused

        init(_ status: OSStatus, _ d: Data?) {
            self = switch status {
            case errSecSuccess: d.flatMap(Relay.decode).map(Kept.found) ?? .missing
            case errSecItemNotFound: .missing
            case errSecUserCanceled, errSecAuthFailed: .refused
            default: .unreadable
            }
        }
        var pairing: Pairing? { if case .found(let p) = self { p } else { nil } }
    }

    static let service = "app.lordmouse.phone"
    private static var place: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "pairing"] }
    /// Settings and the connection may ask at the same moment, and mustn't make two codes.
    private static let making = NSLock()
    /// Once, before the code is used: an old kind of code that no phone is paired with makes way for a new one.
    private static let renewed: Void = { if let p = load().pairing, !p.proven, phones.isEmpty { save(.fresh()) } }()

    /// The code, and a new one if there is none.
    static func current() -> Kept {
        making.lock(); defer { making.unlock() }
        _ = renewed
        return current(load, save)
    }
    static func current(_ load: () -> Kept, _ save: (Pairing) -> Bool) -> Kept {
        let kept = load()
        guard case .missing = kept else { return kept }
        let p = Pairing.fresh()
        return save(p) ? .found(p) : .unreadable
    }
    /// Nil when it can't be read just now.
    public static func pairing() -> Pairing? { current().pairing }
    /// The code comes from the first 0.1.0 and a phone still uses it, so a photo of it is worth more than one of a new code.
    public static var codeIsOld: Bool { !phones.isEmpty && load().pairing.map { !$0.proven } == true }
    /// A new code. Every paired phone must scan again. False if it can't be saved, and then nothing changed.
    @discardableResult public static func renew() -> Bool {
        making.lock(); let saved = save(.fresh()); making.unlock()
        if saved { phones = [] }
        return saved
    }

    private static func load() -> Kept {
        if let f = TestData.folder?.appendingPathComponent("pairing.json") {      // away from the Keychain
            guard FileManager.default.fileExists(atPath: f.path) else { return .missing }
            return (try? Data(contentsOf: f)).map { Kept(errSecSuccess, $0) } ?? .unreadable
        }
        var q = place; q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        return Kept(status, out as? Data)
    }
    @discardableResult private static func save(_ p: Pairing) -> Bool {
        let d = encode(p)
        if let dir = TestData.folder {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            return FileManager.default.createFile(atPath: dir.appendingPathComponent("pairing.json").path, contents: d, attributes: [.posixPermissions: 0o600])
        }
        // Changed in place: deleting the old one first would lose both if the new one can't be written.
        let new: [String: Any] = [kSecValueData as String: d, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(place as CFDictionary, new as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(place.merging(new) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}
