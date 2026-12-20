import CryptoKit
import Foundation
import Security

/// The Mac's end of phone control. Off unless the person turns it on.
/// The Mac connects out to the relay at lordmouse.com; it never listens on the network.
///
/// The QR code holds a room name, a room key and the Mac's public key, after a # so browsers never send them anywhere.
/// A phone says hello sealed with the room key and its own public key. The person approves it on the Mac.
/// From then on each phone has its own key, agreed between the phone and the Mac (P-256 ECDH, HKDF-SHA256, AES-256-GCM),
/// so the relay can't read anything, and nor can someone who only has a photo of the QR code.
public final class Relay: @unchecked Sendable {
    public struct Pairing: Sendable {
        public let room: String                          // names the relay room
        public let key: SymmetricKey                     // only for hellos
        public let mac: P256.KeyAgreement.PrivateKey     // never leaves this Mac
        public static func fresh() -> Pairing {
            Pairing(room: Relay.b64(Data((0..<18).map { _ in UInt8.random(in: 0...255) })), key: SymmetricKey(size: .bits256), mac: .init())
        }
    }
    public struct Phone: Codable, Sendable, Identifiable, Equatable {
        public let id: String, name: String, pub: Data
        public var added = Date(), seen: Date?
        /// Four digits shown on both the phone and the Mac, so the person can tell it's their phone asking.
        public var check: String { Relay.check(pub) }
    }
    public enum Link: Equatable, Sendable { case off, connecting, ready }

    public static var on: Bool {
        get { UserDefaults.standard.bool(forKey: "phone.on") }
        set { UserDefaults.standard.set(newValue, forKey: "phone.on") }
    }
    static var server: String {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["LORDMOUSE_RELAY"] { return s }
        #endif
        return "wss://lordmouse.com/relay/"
    }

    /// An unknown phone asks to pair. Answer with `approve` or `deny`.
    public var onHello: @Sendable (Phone) -> Void = { _ in }
    /// A message from a paired phone. Only ones that open with its key and are fresh arrive here.
    public var onMessage: @Sendable (Phone, [String: Any]) -> Void = { _, _ in }
    public var onLink: @Sendable (Link) -> Void = { _ in }

    private let lock = NSLock()
    private var task: URLSessionWebSocketTask?
    private var running = false
    private var pairing: Pairing?
    private var keys: [String: SymmetricKey] = [:]
    private var waiting: [String: Phone] = [:]      // asked to pair, not answered yet
    private var sentAt: Int64 = 0
    private var seen: [String: Int64] = [:]         // device → newest time accepted, so nothing can be replayed
    private var retry: Double = 1
    private lazy var session = URLSession(configuration: .ephemeral)

    public init() {}

    // MARK: paired phones

    public static var phones: [Phone] {
        get { UserDefaults.standard.data(forKey: "phone.devices").flatMap { try? JSONDecoder().decode([Phone].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "phone.devices"); NotificationCenter.default.post(name: .phonesChanged, object: nil) }
    }
    public static func forget(_ id: String) { phones.removeAll { $0.id == id } }
    static func check(_ pub: Data) -> String {
        String(format: "%04d", Int(SHA256.hash(data: pub).prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) } % 10000))
    }

    public func approve(_ p: Phone) {
        lock.lock(); waiting[p.id] = nil; lock.unlock()
        var all = Self.phones.filter { $0.id != p.id }; var q = p; q.seen = Date(); all.append(q); Self.phones = all
        send(["t": "welcome"], to: p.id)
    }
    public func deny(_ p: Phone) {
        send(["t": "denied"], to: p.id)
        lock.lock(); waiting[p.id] = nil; keys[p.id] = nil; lock.unlock()
    }

    // MARK: pairing, kept in the Keychain

    static let service = "app.lordmouse.phone"
    public static func pairing() -> Pairing {
        if let p = load() { return p }
        let p = Pairing.fresh(); save(p); return p
    }
    /// A new code. Every paired phone must scan again.
    @discardableResult public static func renew() -> Pairing { let p = Pairing.fresh(); save(p); phones = []; return p }

    static func load() -> Pairing? {
        #if DEBUG
        if let dir = ProcessInfo.processInfo.environment["LORDMOUSE_TESTDATA"] {      // test runs keep theirs in a file, away from the Keychain
            return (try? Data(contentsOf: URL(fileURLWithPath: dir + "/pairing.json"))).flatMap(decode)
        }
        #endif
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "pairing",
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return decode(d)
    }
    static func decode(_ d: Data) -> Pairing? {
        guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: String], let room = o["room"],
              let k = o["key"].flatMap(unb64), k.count == 32, let m = o["mac"].flatMap(unb64),
              let mac = try? P256.KeyAgreement.PrivateKey(rawRepresentation: m) else { return nil }
        return Pairing(room: room, key: SymmetricKey(data: k), mac: mac)
    }
    static func save(_ p: Pairing) {
        let d = try! JSONSerialization.data(withJSONObject: ["room": p.room, "key": b64(p.key.withUnsafeBytes { Data($0) }), "mac": b64(p.mac.rawRepresentation)])
        #if DEBUG
        if let dir = ProcessInfo.processInfo.environment["LORDMOUSE_TESTDATA"] { try? d.write(to: URL(fileURLWithPath: dir + "/pairing.json")); return }
        #endif
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "pairing"]
        SecItemDelete(q as CFDictionary)
        var add = q; add[kSecValueData as String] = d; add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    /// What the QR code holds. Everything after # stays on the phone.
    public static func link(_ p: Pairing, name: String) -> URL {
        var c = URLComponents()
        c.queryItems = [.init(name: "r", value: p.room), .init(name: "k", value: b64(p.key.withUnsafeBytes { Data($0) })),
                        .init(name: "m", value: b64(p.mac.publicKey.x963Representation)), .init(name: "n", value: name)]
        return URL(string: "https://lordmouse.com/phone/#" + (c.percentEncodedQuery ?? ""))!
    }

    // MARK: connection

    public func start() {
        lock.lock(); defer { lock.unlock() }
        guard !running else { return }
        running = true; pairing = Self.pairing(); retry = 1; keys = [:]
        connect()
    }
    public func stop() {
        lock.lock(); running = false; let t = task; task = nil; waiting = [:]; lock.unlock()
        t?.cancel(with: .normalClosure, reason: nil)
        onLink(.off)
    }
    /// After a new code: leave the old room and join the new one.
    public func restart() { stop(); start() }

    private func connect() {           // with the lock held
        guard running, let p = pairing, let url = URL(string: Self.server + p.room + "?role=mac") else { return }
        onLink(.connecting)
        let t = session.webSocketTask(with: url)
        t.maximumMessageSize = 64 * 1024
        task = t
        t.resume()
        receive(t)
        ping(t)
    }

    private func receive(_ t: URLSessionWebSocketTask) {
        t.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure:
                self.lock.lock()
                let current = self.task === t
                if current { self.task = nil }
                let wait = self.retry; self.retry = min(self.retry * 2, 60)
                let again = self.running && current
                self.lock.unlock()
                if again {
                    self.onLink(.connecting)
                    DispatchQueue.global().asyncAfter(deadline: .now() + wait) { self.lock.lock(); if self.running, self.task == nil { self.connect() }; self.lock.unlock() }
                }
            case .success(let m):
                self.lock.lock(); self.retry = 1; self.lock.unlock()
                if case .string(let s) = m { self.got(s) }
                self.receive(t)
            }
        }
    }

    private func ping(_ t: URLSessionWebSocketTask) {
        DispatchQueue.global().asyncAfter(deadline: .now() + 25) { [weak self] in
            guard let self else { return }
            self.lock.lock(); let alive = self.running && self.task === t; self.lock.unlock()
            guard alive else { return }
            t.send(.string("ping")) { _ in }
            self.ping(t)
        }
    }

    func got(_ s: String) {
        if s == "pong" { return }
        guard let o = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] else { return }
        if o["relay"] != nil { onLink(.ready); return }           // from the relay itself
        lock.lock(); let p = pairing; lock.unlock()
        guard let p else { return }
        if o["h"] as? Int == 1 { hello(o, p); return }
        let paired = Self.phones
        guard let id = o["d"] as? String, let phone = paired.first(where: { $0.id == id }) ?? waitingPhone(id), let k = key(for: phone, p),
              let msg = Self.open(o, with: k, Self.aad(p, "p2m", id)), fresh(id, msg) else { return }
        guard paired.contains(where: { $0.id == id }) else { send(["t": "wait", "check": phone.check], to: id); return }   // still waiting for the person
        if (phone.seen ?? .distantPast).timeIntervalSinceNow < -3600 {
            var all = Self.phones; if let i = all.firstIndex(where: { $0.id == id }) { all[i].seen = Date(); Self.phones = all }
        }
        onMessage(phone, msg)
    }
    private func waitingPhone(_ id: String) -> Phone? { lock.lock(); defer { lock.unlock() }; return waiting[id] }

    private func hello(_ o: [String: Any], _ p: Pairing) {
        guard let msg = Self.open(o, with: p.key, Self.aad(p, "hello", "")), let id = msg["device"] as? String, (8...64).contains(id.count),
              id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
              let pub = (msg["pub"] as? String).flatMap(Self.unb64), (try? P256.KeyAgreement.PublicKey(x963Representation: pub)) != nil,
              fresh(id, msg) else { return }
        if let known = Self.phones.first(where: { $0.id == id }) {
            guard known.pub == pub else { return }             // someone else using a paired phone's ID
            send(["t": "welcome"], to: id); return
        }
        let name = String((msg["name"] as? String ?? "A phone").prefix(40)).trimmingCharacters(in: .whitespacesAndNewlines)
        let phone = Phone(id: id, name: name.isEmpty ? "A phone" : name, pub: pub)
        lock.lock()
        let asked = waiting[id] != nil
        if asked, waiting[id]?.pub != pub { lock.unlock(); return }
        if !asked, waiting.count >= 3 { lock.unlock(); return }      // a few at a time, so nothing can flood the Mac with questions
        waiting[id] = phone
        lock.unlock()
        send(["t": "wait", "check": phone.check], to: id)
        if !asked { onHello(phone) }
    }

    private func fresh(_ id: String, _ msg: [String: Any]) -> Bool {
        guard let ts = (msg["ts"] as? NSNumber)?.int64Value else { return false }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        lock.lock(); defer { lock.unlock() }
        guard abs(now - ts) < 5 * 60_000, ts > (seen[id] ?? 0) else { return false }
        seen[id] = ts
        return true
    }

    private func key(for phone: Phone, _ p: Pairing) -> SymmetricKey? {
        lock.lock(); let have = keys[phone.id]; lock.unlock()
        if let have { return have }
        guard let k = Self.deviceKey(p, phone.id, phone.pub) else { return nil }
        lock.lock(); keys[phone.id] = k; lock.unlock()
        return k
    }

    /// Seals and sends to one phone.
    public func send(_ obj: [String: Any], to id: String) {
        let phone = Self.phones.first(where: { $0.id == id }) ?? waitingPhone(id)
        lock.lock()
        let p = pairing, t = task
        sentAt = max(Int64(Date().timeIntervalSince1970 * 1000), sentAt + 1)
        var o = obj; o["ts"] = sentAt
        lock.unlock()
        guard let p, let t, let phone, let k = key(for: phone, p), var sealed = Self.seal(o, with: k, Self.aad(p, "m2p", id)) else { return }
        sealed["d"] = id
        guard let d = try? JSONSerialization.data(withJSONObject: sealed), let s = String(data: d, encoding: .utf8) else { return }
        t.send(.string(s)) { _ in }
    }
    /// To every paired phone.
    public func broadcast(_ obj: [String: Any]) { for p in Self.phones { send(obj, to: p.id) } }

    // MARK: sealing. The same steps are in docs/phone/app.js.

    static func aad(_ p: Pairing, _ dir: String, _ id: String) -> Data { Data("lordmouse/1|\(p.room)|\(dir)|\(id)".utf8) }

    static func deviceKey(_ p: Pairing, _ id: String, _ pub: Data) -> SymmetricKey? {
        guard let them = try? P256.KeyAgreement.PublicKey(x963Representation: pub), let s = try? p.mac.sharedSecretFromKeyAgreement(with: them) else { return nil }
        return s.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(p.room.utf8), sharedInfo: Data("lordmouse/1 device \(id)".utf8), outputByteCount: 32)
    }

    static func seal(_ obj: [String: Any], with k: SymmetricKey, _ aad: Data) -> [String: Any]? {
        guard let plain = try? JSONSerialization.data(withJSONObject: obj),
              let box = try? AES.GCM.seal(plain, using: k, nonce: AES.GCM.Nonce(), authenticating: aad) else { return nil }
        return ["v": 1, "n": b64(Data(box.nonce)), "c": b64(box.ciphertext + box.tag)]
    }

    static func open(_ o: [String: Any], with k: SymmetricKey, _ aad: Data) -> [String: Any]? {
        guard o["v"] as? Int == 1, let n = (o["n"] as? String).flatMap(unb64), n.count == 12, let c = (o["c"] as? String).flatMap(unb64), c.count > 16,
              let nonce = try? AES.GCM.Nonce(data: n),
              let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: c.dropLast(16), tag: c.suffix(16)),
              let plain = try? AES.GCM.open(box, using: k, authenticating: aad) else { return nil }
        return (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any]
    }

    static func b64(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    static func unb64(_ s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        return Data(base64Encoded: t)
    }
}

public extension Notification.Name { static let phonesChanged = Notification.Name("LordMousePhonesChanged") }
