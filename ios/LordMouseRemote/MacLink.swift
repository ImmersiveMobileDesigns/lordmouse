import CryptoKit
import Foundation
import Security
import SwiftUI

/// The phone's end of LordMouse phone control. The same protocol as docs/phone/app.js,
/// and the Mac's end is Sources/LordMouseCore/Relay.swift.
@MainActor final class MacLink: ObservableObject {
    enum Stage: Equatable { case unpaired, offline, connecting, waiting(String), ready, denied }
    struct Line: Identifiable, Equatable { let id = UUID(); let ok: Bool; let text: String }
    /// `id` is a number or text, whichever came with the question. It goes back the same way, or the answer doesn't count.
    struct Question: Equatable { let id: AnyHashable; let text: String; let detail: String? }
    struct Pairing: Codable, Equatable { let r: String, k: String, m: String, n: String }

    @Published private(set) var stage: Stage = .unpaired
    @Published private(set) var macName = ""
    @Published private(set) var phase = "idle"          // idle, working, asking, listening, finished
    @Published private(set) var app = ""
    @Published private(set) var now = ""
    @Published private(set) var lines: [Line] = []
    @Published private(set) var question: Question? { didSet { if let q = question, q != oldValue { announce(q) } } }
    @Published private(set) var chips: [String] = []
    @Published private(set) var demo = false
    @Published var demoScreen = DemoMac.Screen()
    var busy: Bool { ["working", "asking", "listening"].contains(phase) }

    private var pairing: Pairing?
    private var me: (id: String, key: P256.KeyAgreement.PrivateKey)?
    private var roomKey: SymmetricKey?, myKey: SymmetricKey?
    private var pass = ""          // shows the relay that this phone is paired, so nobody else can take its place
    private var task: URLSessionWebSocketTask?
    private var retry: Double = 1, sentAt: Int64 = 0, newest: Int64 = 0
    private var pinger: Task<Void, Never>?, unanswered: Task<Void, Never>?
    private let session = URLSession(configuration: .ephemeral)
    private let demoMac = DemoMac()

    static var relay: String {
        #if DEBUG
        let a = ProcessInfo.processInfo.arguments          // -relay ws://… in test runs
        if let i = a.firstIndex(of: "-relay"), a.indices.contains(i + 1) { return a[i + 1] }
        #endif
        return "wss://lordmouse.com/relay/"
    }

    init() {
        if let d = Keychain.read("pairing"), let p = try? JSONDecoder().decode(Pairing.self, from: d) { use(p) }
    }

    // MARK: pairing

    /// From the QR code on the Mac: https://lordmouse.com/phone/#r=…&k=…&m=…&n=…
    @discardableResult func pair(_ text: String) -> Bool {
        guard let hash = text.split(separator: "#", maxSplits: 1).dropFirst().first,
              let items = URLComponents(string: "x:?" + hash)?.queryItems else { return false }
        func v(_ n: String) -> String? { items.first { $0.name == n }?.value }
        guard let r = v("r"), let k = v("k"), let m = v("m"), b64d(k)?.count == 32, let mk = b64d(m),
              (try? P256.KeyAgreement.PublicKey(x963Representation: mk)) != nil else { return false }
        let p = Pairing(r: r, k: k, m: m, n: v("n") ?? "your Mac")
        if pairing?.r != p.r { Keychain.delete("device") }      // a new Mac or a new code: a new phone identity
        Keychain.write("pairing", try! JSONEncoder().encode(p))
        disconnect(); demoMac.stop(); demo = false; clear()
        use(p)
        return true
    }

    private func use(_ p: Pairing) {
        pairing = p; macName = p.n
        me = identity()
        guard let me, let k = b64d(p.k), let m = b64d(p.m), let mac = try? P256.KeyAgreement.PublicKey(x963Representation: m),
              let shared = try? me.key.sharedSecretFromKeyAgreement(with: mac) else { stage = .unpaired; return }
        roomKey = SymmetricKey(data: k)
        myKey = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(p.r.utf8), sharedInfo: Data("lordmouse/1 device \(me.id)".utf8), outputByteCount: 32)
        pass = b64(shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(p.r.utf8), sharedInfo: Data("lordmouse/1 relay \(me.id)".utf8), outputByteCount: 32).withUnsafeBytes { Data($0) })
        stage = .offline
        connect()
    }

    private func identity() -> (id: String, key: P256.KeyAgreement.PrivateKey) {
        if let d = Keychain.read("device"), d.count > 32, let id = String(data: d.prefix(d.count - 32), encoding: .utf8),
           let k = try? P256.KeyAgreement.PrivateKey(rawRepresentation: d.suffix(32)) { return (id, k) }
        let id = b64(Data((0..<16).map { _ in UInt8.random(in: 0...255) })), k = P256.KeyAgreement.PrivateKey()
        Keychain.write("device", Data(id.utf8) + k.rawRepresentation)
        return (id, k)
    }

    func unpair() { forget(); stage = .unpaired }
    private func forget() {
        disconnect()
        Keychain.delete("pairing"); Keychain.delete("device")
        pairing = nil; me = nil; macName = ""; clear()
    }

    /// Lets someone try the app without a Mac. Nothing leaves the phone. It starts with the check a real Mac makes.
    func startDemo() { disconnect(); demo = true; demoScreen = .init(); macName = "Demo Mac"; clear(); stage = .waiting(DemoMac.code) }
    func allowDemo() { stage = .ready; chips = DemoMac.examples }
    func loseDemo() { stopMac(); clear(); stage = .offline }
    func endDemo() { demoMac.stop(); demo = false; macName = ""; clear(); if let p = pairing { use(p) } else { stage = .unpaired } }

    private func clear() { phase = "idle"; app = ""; now = ""; lines = []; question = nil; chips = [] }

    // MARK: connection

    func tryAgain() { if demo { allowDemo() } else { disconnect(); connect() } }

    func connect() {
        guard !demo, let p = pairing, task == nil, let url = URL(string: Self.relay + p.r + "?role=phone&pass=" + pass) else { return }
        if stage != .ready, case .waiting = stage {} else if stage != .ready { stage = .connecting }
        let t = session.webSocketTask(with: url)
        t.maximumMessageSize = 64 * 1024
        task = t
        t.resume()
        receive(t)
        pinger?.cancel()
        pinger = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(25))
                guard let self, self.task === t else { return }
                t.send(.string("ping")) { _ in }
            }
        }
    }

    func disconnect() {
        pinger?.cancel(); unanswered?.cancel(); task?.cancel(with: .normalClosure, reason: nil); task = nil
    }

    private func receive(_ t: URLSessionWebSocketTask) {
        t.receive { [weak self] result in
            Task { @MainActor in
                guard let self, self.task === t else { return }
                switch result {
                case .failure:
                    self.task = nil
                    self.lost()
                    let wait = self.retry; self.retry = min(self.retry * 2, 30)
                    try? await Task.sleep(for: .seconds(wait))
                    if self.task == nil, UIApplication.shared.applicationState != .background { self.connect() }
                case .success(let m):
                    self.retry = 1
                    if case .string(let s) = m { await self.got(s) }
                    self.receive(t)
                }
            }
        }
    }

    private func got(_ s: String) async {
        if s == "pong" { return }
        guard let o = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] else { return }
        if let r = o["relay"] as? String {
            if r == "mac-online" { await hello() } else { lost() }
            return
        }
        guard let me, o["d"] as? String == me.id, let k = myKey, let m = open(o, k, aad("m2p", me.id)),
              let ts = (m["ts"] as? NSNumber)?.int64Value, ts > newest, abs(Self.ms() - ts) < 5 * 60_000 else { return }
        newest = ts
        unanswered?.cancel()
        switch m["t"] as? String {
        case "wait": stage = .waiting(m["check"] as? String ?? "")
        case "welcome": stage = .ready; send(["t": "status"])
        case "denied": forget(); stage = .denied
        case "note": now = m["text"] as? String ?? ""; lines = []; app = ""; phase = "idle"
        case "state": apply(m)
        default: break
        }
    }

    private func apply(_ m: [String: Any]) {
        if stage != .ready { stage = .ready }
        phase = m["phase"] as? String ?? "idle"
        app = m["app"] as? String ?? ""
        now = m["now"] as? String ?? ""
        lines = (m["lines"] as? [[String: Any]] ?? []).suffix(8).map { Line(ok: $0["ok"] as? Bool ?? true, text: $0["text"] as? String ?? "") }
        let q = (m["question"] as? [String: Any]).flatMap { q -> Question? in
            guard let id = (q["id"] as? Int).map(AnyHashable.init) ?? (q["id"] as? String).map(AnyHashable.init), let text = q["text"] as? String else { return nil }
            return Question(id: id, text: text, detail: q["detail"] as? String)
        }
        question = q
        chips = Array((m["chips"] as? [String] ?? []).prefix(6))
    }

    private func hello() async {
        guard let me, let roomKey, let task else { return }
        guard var box = seal(["device": me.id, "name": UIDevice.current.model, "pub": b64(me.key.publicKey.x963Representation), "ts": stamp()], roomKey, aad("hello", "")) else { return }
        box["h"] = 1
        if let d = try? JSONSerialization.data(withJSONObject: box) { try? await task.send(.string(String(decoding: d, as: UTF8.self))) }
        expectAnswer()
    }

    /// A Mac answers within a moment. If it doesn't, it was removed, went to sleep or crashed, so say so instead of waiting forever.
    private func expectAnswer() {
        unanswered?.cancel()
        unanswered = Task { try? await Task.sleep(for: .seconds(10)); if !Task.isCancelled { lost() } }
    }
    private func lost() {
        unanswered?.cancel()
        guard stage != .denied, stage != .unpaired else { return }
        phase = "idle"; now = ""; question = nil; stage = .offline
    }

    private func announce(_ q: Question) {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        AccessibilityNotification.Announcement("LordMouse asks first. \(q.text)?").post()
    }

    // MARK: asking the Mac

    /// The Mac takes no request longer than this.
    static func tooLong(_ request: String) -> Bool { request.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count > 2000 }
    func ask(_ request: String) {
        let r = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !r.isEmpty else { return }
        if demo { demoMac.run(r, on: self); return }
        phase = "working"; now = r; lines = []; question = nil
        send(["t": "do", "request": r])
    }
    func answer(_ yes: Bool) {
        guard let q = question else { return }
        question = nil
        if demo { demoMac.answer(yes); return }
        send(["t": "answer", "q": q.id.base, "yes": yes])
    }
    func stopMac() {
        if demo { demoMac.stop(); show(phase: "finished", lines: [.init(ok: false, text: "Stopped.")]) } else { send(["t": "stop"]) }
    }
    /// The connection closes in the background, so coming back opens a new one. The Mac then says where it is.
    func refresh() {
        if demo { return }
        if task == nil { connect() } else if stage == .ready { send(["t": "status"]) }
    }

    private func send(_ obj: [String: Any]) {
        guard let me, let k = myKey, let task else { lost(); return }
        var o = obj; o["device"] = me.id; o["ts"] = stamp()
        guard var box = seal(o, k, aad("p2m", me.id)) else { return }
        box["d"] = me.id
        if let d = try? JSONSerialization.data(withJSONObject: box) { task.send(.string(String(decoding: d, as: UTF8.self))) { _ in } }
        if ["do", "status"].contains(obj["t"] as? String) { expectAnswer() }
    }

    // For DemoMac.
    func show(phase: String, app: String = "", now: String = "", lines: [Line] = [], question: Question? = nil) {
        self.phase = phase; self.app = app; self.now = now; self.lines = lines; self.question = question
    }

    // MARK: sealing

    private func aad(_ dir: String, _ id: String) -> Data { Data("lordmouse/1|\(pairing?.r ?? "")|\(dir)|\(id)".utf8) }
    private static func ms() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    private func stamp() -> Int64 { sentAt = max(Self.ms(), sentAt + 1); return sentAt }

    private func seal(_ obj: [String: Any], _ k: SymmetricKey, _ aad: Data) -> [String: Any]? {
        guard let plain = try? JSONSerialization.data(withJSONObject: obj),
              let box = try? AES.GCM.seal(plain, using: k, nonce: AES.GCM.Nonce(), authenticating: aad) else { return nil }
        return ["v": 1, "n": b64(Data(box.nonce)), "c": b64(box.ciphertext + box.tag)]
    }
    private func open(_ o: [String: Any], _ k: SymmetricKey, _ aad: Data) -> [String: Any]? {
        guard o["v"] as? Int == 1, let n = (o["n"] as? String).flatMap(b64d), n.count == 12, let c = (o["c"] as? String).flatMap(b64d), c.count > 16,
              let nonce = try? AES.GCM.Nonce(data: n), let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: c.dropLast(16), tag: c.suffix(16)),
              let plain = try? AES.GCM.open(box, using: k, authenticating: aad) else { return nil }
        return (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any]
    }
}

func b64(_ d: Data) -> String {
    d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}
func b64d(_ s: String) -> Data? {
    var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    while t.count % 4 != 0 { t += "=" }
    return Data(base64Encoded: t)
}

/// The pairing and this phone's private key live only in the Keychain, on this device.
enum Keychain {
    static let service = "app.lordmouse.remote"
    static func read(_ a: String) -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: a,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }
    static func write(_ a: String, _ d: Data) {
        delete(a)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: a,
                                kSecValueData as String: d, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(q as CFDictionary, nil)
    }
    static func delete(_ a: String) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: a] as CFDictionary)
    }
}
