import AppKit
import CryptoKit
import Network

/// The Mac's end of phone control. Off unless the person turns it on.
/// The Mac connects out to the relay at lordmouse.com; it never listens on the network.
///
/// The QR code holds a room name, a room key and the Mac's public key, after a # so browsers never send them anywhere.
/// A phone says hello sealed with the room key and its own public key. The person approves it on the Mac.
/// From then on each phone has its own key, agreed between the phone and the Mac (P-256 ECDH, HKDF-SHA256, AES-256-GCM),
/// so the relay can't read anything, and nor can someone who only has a photo of the QR code.
///
/// The Mac and its paired phones also prove themselves to the relay, so someone with that photo can't take their places.
/// Each shows a pass that isn't in the code. The relay only compares hashes: the room is named after the hash of the Mac's pass,
/// and the Mac says which hashes belong to its paired phones.
public final class Relay: @unchecked Sendable {
    public struct Pairing: Sendable {
        public let room: String                          // names the relay room
        public let key: SymmetricKey                     // only for hellos
        public let mac: P256.KeyAgreement.PrivateKey     // never leaves this Mac
        public static func fresh() -> Pairing {
            let mac = P256.KeyAgreement.PrivateKey()
            return Pairing(room: Relay.hash(Relay.pass(mac)), key: SymmetricKey(size: .bits256), mac: mac)
        }
        /// Whether this Mac can prove to the relay that the room is its own. Codes made by the first 0.1.0 (build 8) have a random room name.
        var proven: Bool { room == Relay.hash(Relay.pass(mac)) }
    }
    public struct Phone: Codable, Sendable, Identifiable, Equatable {
        public let id: String, name: String, pub: Data
        public var added = Date(), seen: Date?
        /// Four digits shown on both the phone and the Mac, so the person can tell it's their phone asking.
        public var check: String { Relay.check(pub) }
    }
    /// `unreadable`: the pairing code can't be read from the Keychain, so there is nothing to connect with yet.
    public enum Link: Equatable, Sendable { case off, connecting, ready, unreadable }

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
    private var hellos: [String: Int64] = [:]       // unknown device → newest hello, so one that was turned down isn't asked about again
    private var refused = 0                         // phones turned down in a row
    private var line = Line(), turn = 0, network: NWPathMonitor?, reached: Bool?
    var pace = Pace(), read: @Sendable () -> Kept = { Relay.current() }, at: String?      // tests put in their own
    private lazy var session = URLSession(configuration: .ephemeral)
    var posted: ((String) -> Void)?                 // tests read what would go to the relay
    #if DEBUG
    public var said: (([String: Any], String) -> Void)?      // and the app's own test what a phone is told
    #endif

    /// After this many were turned down in a row, no more are asked about until the person looks at the phones in Settings:
    /// someone with a photo of the code can't go on until a tired person says yes.
    static let refusals = 5

    public init() {
        NotificationCenter.default.addObserver(forName: .phonesChanged, object: nil, queue: nil) { [weak self] _ in self?.tellPhones() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak self] _ in self?.lookAgain() }
    }
    init(pairing: Pairing) { self.pairing = pairing }      // tests: never connects

    // MARK: paired phones

    public static var phones: [Phone] {
        get { UserDefaults.standard.data(forKey: "phone.devices").flatMap { try? JSONDecoder().decode([Phone].self, from: $0) } ?? [] }
        set { changePhones { $0 = newValue } }
    }
    /// Reads the list, changes it and writes it, one at a time: a phone's message comes on another thread than the Remove button, and must
    /// not write back a list from before that. Told afterwards, because whoever hears of it may ask for the list, or change it.
    private static let phonesLock = NSLock()
    static func changePhones(_ change: (inout [Phone]) -> Void) {
        phonesLock.withLock { var all = phones; change(&all); UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: "phone.devices") }
        NotificationCenter.default.post(name: .phonesChanged, object: nil)
    }
    public static func forget(_ id: String) { changePhones { $0.removeAll { $0.id == id } } }
    static func check(_ pub: Data) -> String {
        String(format: "%04d", Int(SHA256.hash(data: pub).prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) } % 10000))
    }

    /// False if it isn't waiting any more, as when the code was renewed meanwhile.
    @discardableResult public func approve(_ p: Phone) -> Bool {
        lock.lock(); let waits = waiting.removeValue(forKey: p.id)?.pub == p.pub; if waits { refused = 0 }; lock.unlock()
        guard waits else { return false }
        var q = p; q.seen = Date()
        Self.changePhones { all in all.removeAll { $0.id == p.id }; all.append(q) }
        send(["t": "welcome"], to: p.id)
        return true
    }
    /// True when that was one too many: from now on nobody is asked about, until `askAgain`.
    @discardableResult public func deny(_ p: Phone) -> Bool {
        send(["t": "denied"], to: p.id)
        lock.lock(); defer { lock.unlock() }
        keys[p.id] = nil
        guard waiting.removeValue(forKey: p.id) != nil else { return false }
        refused += 1
        return refused == Self.refusals
    }
    /// The person looks at their phones in Settings, so new ones may ask again.
    public func askAgain() { lock.lock(); refused = 0; lock.unlock() }

    // MARK: the pairing. `RelayPairing` keeps it.

    static func decode(_ d: Data) -> Pairing? {
        guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: String], let room = o["room"],
              let k = o["key"].flatMap(unb64), k.count == 32, let m = o["mac"].flatMap(unb64),
              let mac = try? P256.KeyAgreement.PrivateKey(rawRepresentation: m) else { return nil }
        return Pairing(room: room, key: SymmetricKey(data: k), mac: mac)
    }
    static func encode(_ p: Pairing) -> Data {
        try! JSONSerialization.data(withJSONObject: ["room": p.room, "key": b64(p.key.withUnsafeBytes { Data($0) }), "mac": b64(p.mac.rawRepresentation)])
    }

    /// What the QR code holds. Everything after # stays on the phone.
    public static func link(_ p: Pairing, name: String) -> URL {
        var c = URLComponents()
        c.queryItems = [.init(name: "r", value: p.room), .init(name: "k", value: b64(p.key.withUnsafeBytes { Data($0) })),
                        .init(name: "m", value: b64(p.mac.publicKey.x963Representation)), .init(name: "n", value: name)]
        return URL(string: "https://lordmouse.com/phone/#" + (c.percentEncodedQuery ?? ""))!
    }

    // MARK: connection

    /// How long, in seconds, things may take. A connection that lasted for `held` was a good one.
    struct Pace { var ping = 25.0, answer = 15.0, soon = 5.0, held = 20.0, keychain = 30.0 }
    /// How the connection is doing.
    struct Line {
        var began = Date(), heard = Date(), retry = 1.0
        /// It is gone: how long to wait before the next one. Longer each time, unless this one held. One that is taken and dropped at once doesn't count.
        mutating func wait(held: Double, now: Date = Date()) -> Double {
            if now.timeIntervalSince(began) > held { retry = 1 }
            defer { retry = min(retry * 2, 60) }
            return retry
        }
    }

    public func start() {
        lock.lock()
        guard !running else { lock.unlock(); return }
        running = true; turn += 1; pairing = nil; line.retry = 1; keys = [:]
        let n = turn
        watchNetwork()
        lock.unlock()
        onLink(.connecting)
        begin(n)
    }
    public func stop() {
        lock.lock(); running = false; turn += 1; refused = 0; let t = task; task = nil; waiting = [:]; network?.cancel(); network = nil; lock.unlock()
        t?.cancel(with: .normalClosure, reason: nil)
        onLink(.off)
    }

    /// Reads the code, which can take as long as macOS asks the person about it, and connects.
    private func begin(_ n: Int) {
        DispatchQueue.global().async { [self] in
            let kept = read()
            lock.lock(); defer { lock.unlock() }
            guard running, turn == n, pairing == nil else { return }
            if let p = kept.pairing { pairing = p; connect(); return }
            onLink(.unreadable)
            if case .refused = kept { return }
            DispatchQueue.global().asyncAfter(deadline: .now() + pace.keychain) { [weak self] in self?.begin(n) }
        }
    }
    /// The person looks at the phones in Settings: the code is read again, if it couldn't be before.
    public func readAgain() {
        lock.lock(); let n = turn + 1, needed = running && pairing == nil; if needed { turn = n }; lock.unlock()
        if needed { begin(n) }
    }

    private func connect() {           // with the lock held
        guard running, task == nil, let p = pairing, let url = URL(string: address(p)) else { return }
        onLink(.connecting)
        let t = session.webSocketTask(with: url)
        t.maximumMessageSize = 64 * 1024
        task = t
        line.began = Date(); line.heard = line.began
        t.resume()
        t.send(.string(Self.list(p))) { _ in }
        receive(t)
        ping(t)
    }
    private func address(_ p: Pairing) -> String { (at ?? Self.server) + Self.path(p) }
    static func address(_ p: Pairing) -> String { server + path(p) }
    private static func path(_ p: Pairing) -> String { p.room + "?role=mac" + (p.proven ? "&pass=" + pass(p.mac) : "") }

    /// A phone was let in or removed.
    private func tellPhones() {
        lock.lock(); let p = pairing, t = task; lock.unlock()
        if let p, let t { t.send(.string(Self.list(p))) { _ in } }
    }
    /// Tells the relay which phones are paired, by the hash of what each shows it. The relay takes the newest 50.
    static func list(_ p: Pairing) -> String {
        "{\"phones\":[" + phones.suffix(50).compactMap { pass(p, $0.id, $0.pub) }.map { "\"" + hash($0) + "\"" }.joined(separator: ",") + "]}"
    }

    private func receive(_ t: URLSessionWebSocketTask) {
        t.receive { [weak self] result in
            guard let self else { return }
            guard case .success(let m) = result else { self.lost(t); return }
            self.lock.lock(); let current = self.task === t; if current { self.line.heard = Date() }; self.lock.unlock()
            guard current else { return }
            if case .string(let s) = m { self.got(s) }
            self.receive(t)
        }
    }

    /// The connection is gone, or as good as gone. The next one follows after a while.
    private func lost(_ t: URLSessionWebSocketTask) {
        lock.lock()
        guard task === t else { lock.unlock(); return }
        task = nil
        let wait = line.wait(held: pace.held)
        lock.unlock()
        t.cancel()
        onLink(.connecting)
        DispatchQueue.global().asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            self.lock.lock(); self.connect(); self.lock.unlock()
        }
    }

    private func ping(_ t: URLSessionWebSocketTask) {
        DispatchQueue.global().asyncAfter(deadline: .now() + pace.ping) { [weak self] in
            guard let self, self.isUp(t) else { return }
            self.check(t, within: self.pace.answer)
            self.ping(t)
        }
    }
    private func isUp(_ t: URLSessionWebSocketTask) -> Bool { lock.lock(); defer { lock.unlock() }; return running && task === t }
    /// The relay answers a ping at once. No answer means the network changed or went away, which nobody tells us.
    private func check(_ t: URLSessionWebSocketTask, within seconds: Double) {
        let asked = Date()
        t.send(.string("ping")) { _ in }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self else { return }
            self.lock.lock(); let silent = self.line.heard < asked; self.lock.unlock()
            if silent { self.lost(t) }
        }
    }

    /// The Mac woke up, or is on another network: the connection may be dead without a word, and waiting longer has no point.
    func lookAgain() {
        lock.lock()
        guard running else { lock.unlock(); return }
        line.retry = 1
        let t = task
        connect()      // if there is none
        lock.unlock()
        if let t { check(t, within: pace.soon) }
    }
    private func watchNetwork() {      // with the lock held
        let n = NWPathMonitor()
        reached = nil; network = n
        n.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.lock(); let first = self.reached == nil; self.reached = path.status == .satisfied; self.lock.unlock()
            if !first, path.status == .satisfied { self.lookAgain() }      // the first one only says how it is
        }
        n.start(queue: .global(qos: .utility))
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
              let msg = Self.open(o, with: k, Self.aad(p, "p2m", id)), counts(id, msg, paired) else { return }
        guard paired.contains(where: { $0.id == id }) else { send(["t": "wait", "check": phone.check], to: id); return }   // still waiting for the person
        if (phone.seen ?? .distantPast).timeIntervalSinceNow < -3600 {
            Self.changePhones { all in if let i = all.firstIndex(where: { $0.id == id }) { all[i].seen = Date() } }
        }
        onMessage(phone, msg)
    }
    private func waitingPhone(_ id: String) -> Phone? { lock.lock(); defer { lock.unlock() }; return waiting[id] }

    private func hello(_ o: [String: Any], _ p: Pairing) {
        guard let msg = Self.open(o, with: p.key, Self.aad(p, "hello", "")), let id = msg["device"] as? String, (8...64).contains(id.count),
              id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
              let pub = (msg["pub"] as? String).flatMap(Self.unb64), (try? P256.KeyAgreement.PublicKey(x963Representation: pub)) != nil,
              let ts = Self.time(msg), abs(Self.now() - ts) < Self.window else { return }
        // Anyone who has seen the QR code can write a hello, with any ID and any time in it. So a hello never decides which of a
        // phone's messages still count, and a paired phone's is always answered: "welcome" gives nothing away and starts nothing.
        if let known = Self.phones.first(where: { $0.id == id }) {
            guard known.pub == pub else { return }             // someone else using a paired phone's ID
            send(["t": "welcome"], to: id); return
        }
        let phone = Phone(id: id, name: Self.tidy(msg["name"] as? String), pub: pub)
        lock.lock()
        let asked = waiting[id] != nil
        if asked, waiting[id]?.pub != pub { lock.unlock(); return }
        if !asked, refused >= Self.refusals || waiting.count >= 3 { lock.unlock(); return }      // a few at a time, so nothing can flood the Mac with questions
        guard ts > (hellos[id] ?? 0) else { lock.unlock(); return }
        hellos = hellos.filter { $0.value > Self.now() - Self.window }; hellos[id] = ts
        waiting[id] = phone
        lock.unlock()
        send(["t": "wait", "check": phone.check], to: id)
        if !asked { onHello(phone) }
    }

    /// A phone's name as it may be shown and written down: one short line that can't fake the words around it, and none of LordMouse's own.
    static func tidy(_ name: String?) -> String {
        AgentName.clean(name.map { $0.map { "\"“”„«»".contains($0) ? " " : String($0) }.joined() }, phones: []) ?? "A phone"
    }

    /// How far a message's time may be from this Mac's, in milliseconds: phones' clocks differ a little.
    static let window: Int64 = 5 * 60_000
    static func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    private static func time(_ msg: [String: Any]) -> Int64? { (msg["ts"] as? NSNumber)?.int64Value }

    /// Whether a phone's message is new. Only for messages that opened with that phone's own key.
    /// The newest time is written down before the message is acted on, so an old one doesn't count again after LordMouse restarts.
    private func counts(_ id: String, _ msg: [String: Any], _ paired: [Phone]) -> Bool {
        guard let ts = Self.time(msg) else { return false }
        lock.lock(); defer { lock.unlock() }
        var newest = UserDefaults.standard.dictionary(forKey: "phone.newest") as? [String: Int64] ?? [:]
        guard Self.isNew(ts, from: id, &newest, now: Self.now(), paired: Set(paired.map(\.id))) else { return false }
        UserDefaults.standard.set(newest, forKey: "phone.newest")
        return true
    }
    static func isNew(_ ts: Int64, from id: String, _ newest: inout [String: Int64], now: Int64, paired: Set<String>) -> Bool {
        var last = newest[id] ?? 0
        // Further ahead than any message may be: this Mac's clock was wrong then. It mustn't keep the phone out until that day comes.
        if last > now + window { last = now }
        guard abs(now - ts) < window, ts > last else { return false }
        newest[id] = ts
        // Of a phone that was removed or never let in, it's kept only for as long as its messages could still count.
        newest = newest.filter { paired.contains($0.key) || $0.value > now - window }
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
        #if DEBUG
        said?(obj, id)
        #endif
        guard let p, t != nil || posted != nil, let phone, let k = key(for: phone, p), var sealed = Self.seal(o, with: k, Self.aad(p, "m2p", id)) else { return }
        sealed["d"] = id
        guard let d = try? JSONSerialization.data(withJSONObject: sealed), let s = String(data: d, encoding: .utf8) else { return }
        posted?(s); t?.send(.string(s)) { _ in }
    }
    /// To every paired phone.
    public func broadcast(_ obj: [String: Any]) { for p in Self.phones { send(obj, to: p.id) } }

    // MARK: sealing. The same steps are in docs/phone/app.js.

    static func aad(_ p: Pairing, _ dir: String, _ id: String) -> Data { Data("lordmouse/1|\(p.room)|\(dir)|\(id)".utf8) }

    static func deviceKey(_ p: Pairing, _ id: String, _ pub: Data) -> SymmetricKey? {
        guard let them = try? P256.KeyAgreement.PublicKey(x963Representation: pub), let s = try? p.mac.sharedSecretFromKeyAgreement(with: them) else { return nil }
        return s.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(p.room.utf8), sharedInfo: Data("lordmouse/1 device \(id)".utf8), outputByteCount: 32)
    }

    /// What this Mac shows the relay, made from its private key.
    static func pass(_ mac: P256.KeyAgreement.PrivateKey) -> String {
        text(HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: mac.rawRepresentation), info: Data("lordmouse/1 relay mac".utf8), outputByteCount: 32))
    }
    /// What a phone shows the relay, made from the secret it shares with this Mac, apart from the key that seals messages.
    static func pass(_ p: Pairing, _ id: String, _ pub: Data) -> String? {
        guard let them = try? P256.KeyAgreement.PublicKey(x963Representation: pub), let s = try? p.mac.sharedSecretFromKeyAgreement(with: them) else { return nil }
        return text(s.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(p.room.utf8), sharedInfo: Data("lordmouse/1 relay \(id)".utf8), outputByteCount: 32))
    }
    static func hash(_ pass: String) -> String { b64(Data(SHA256.hash(data: Data(pass.utf8)))) }
    private static func text(_ k: SymmetricKey) -> String { b64(k.withUnsafeBytes { Data($0) }) }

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
