import AppKit
import CryptoKit
import Foundation
import Security

/// Where the task that runs, and those that were left, are written down, sealed with a key that never leaves this Mac's keychain. Without the key nothing is written.
struct Kept: Sendable {
    let folder: URL, key: @Sendable () -> SymmetricKey?
    static var real: Kept { Kept(folder: History.file.deletingLastPathComponent(), key: { ownKey }) }

    /// The task that runs, and those that can be gone on with.
    var file: URL { folder.appendingPathComponent("unfinished.bin") }
    var others: URL { folder.appendingPathComponent("left.bin") }
    /// How it was kept before, in plain words. Read once, and removed.
    var old: URL { folder.appendingPathComponent("unfinished.json") }

    /// What was there before must go if this can't be written: it says that a step to come wasn't begun.
    func write(_ u: Unfinished) { if seal(u, to: file) { try? FileManager.default.removeItem(at: old) } else { forget() } }
    /// Without the key nobody can tell what is there. macOS may give it next time, so it isn't thrown away for that.
    var isLocked: Bool { key() == nil }
    func write(_ all: [Unfinished]) { if !all.isEmpty, isLocked { return }; if all.isEmpty || !seal(all, to: others) { try? FileManager.default.removeItem(at: others) } }
    func read() -> Unfinished? { unseal(file) ?? (try? Data(contentsOf: old)).flatMap { try? JSONDecoder().decode(Unfinished.self, from: $0) } }
    func readOthers() -> [Unfinished] { unseal(others) ?? [] }
    func forget() { for f in [file, old] { try? FileManager.default.removeItem(at: f) } }
    func forgetAll() { forget(); try? FileManager.default.removeItem(at: others) }

    private func seal(_ x: some Encodable, to f: URL) -> Bool {
        guard let k = key(), let d = try? JSONEncoder().encode(x), let sealed = try? AES.GCM.seal(d, using: k).combined else { return false }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do { try sealed.write(to: f, options: .atomic) } catch { return false }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: f.path)
        return true
    }
    private func unseal<T: Decodable>(_ f: URL) -> T? {
        guard let d = try? Data(contentsOf: f), let k = key(), let box = try? AES.GCM.SealedBox(combined: d), let plain = try? AES.GCM.open(box, using: k) else { return nil }
        return try? JSONDecoder().decode(T.self, from: plain)
    }

    /// Asked for once: a step isn't to wait for the keychain each time.
    private static let ownKey: SymmetricKey? = {
        if let dir = TestData.folder {      // away from the keychain
            let f = dir.appendingPathComponent("unfinished.key")
            if let d = try? Data(contentsOf: f), d.count == 32 { return SymmetricKey(data: d) }
            let k = SymmetricKey(size: .bits256)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            return FileManager.default.createFile(atPath: f.path, contents: k.withUnsafeBytes { Data($0) }, attributes: [.posixPermissions: 0o600]) ? k : nil
        }
        #if DEBUG
        return nil
        #else
        let its: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.lordmouse.mac.unfinished", kSecAttrAccount as String: "key"]
        var out: CFTypeRef?
        let got = SecItemCopyMatching(its.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 } as CFDictionary, &out)
        if got == errSecSuccess, let d = out as? Data, d.count == 32 { return SymmetricKey(data: d) }
        guard got == errSecItemNotFound else { return nil }
        let k = SymmetricKey(size: .bits256)
        let add = its.merging([kSecValueData as String: k.withUnsafeBytes { Data($0) }, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess ? k : nil
        #endif
    }()
}

/// What isn't written to disk in plain words anywhere: see `Secrets`.
enum Secret {
    static func isIn(_ s: String) -> Bool { Secrets.holds(s) }
    static func bare(_ s: String) -> String { Secrets.bare(s) }
    /// A line as it may be kept, or only a mark for it.
    static func sifted(_ s: String) -> String {
        // The same steps are written down again with each new one, and looking through them all takes a while.
        if let known = lock.withLock({ seen[s] }) { return known }
        let t = bare(s), out = isIn(t) ? "…" : t
        lock.withLock { if seen.count > 500 { seen = [:] }; seen[s] = out }
        return out
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen: [String: String] = [:]
}

/// A step that must not happen twice, by what it does: "press Send" is the same whatever number the button has.
struct Once: Codable, Equatable, Sendable {
    /// press, click, keys, type, email or drag.
    var does: String, name: String
    /// It may be what sends, pays, deletes or posts: by its name, or as nobody can tell.
    var sends: Bool

    /// Whether doing this could be doing that a second time.
    func couldBe(_ was: Once) -> Bool { (sends && was.sends) || (does == was.does && plain == was.plain) }
    private var plain: String { name.lowercased().replacingOccurrences(of: #"\s*#\d+$"#, with: "", options: .regularExpression) }
    var step: Said {
        switch does {
        case "press": Step.press(Control(role: "Button", label: name.isEmpty ? Screen.noName : name))
        case "click": name.isEmpty ? Said("Click that spot") : Step.click(name, right: false, count: 1)
        case "keys": Step.keys(name)
        case "email": Step.email("")
        case "drag": Step.drag(name, onto: nil)
        default: name.isEmpty ? Step.paste(into: nil) : sends ? Said("Type this in \(name) and press Return") : Said("Type this in \(name)")
        }
    }
    /// The one of these that a step is most like.
    func like(_ all: [Once]) -> Once? { all.first { $0 == self } ?? all.first { couldBe($0) && plain == $0.plain } ?? all.first(where: couldBe) }
}

extension Agent {
    /// How far a task has got, for `Unfinished`.
    public struct Progress: Sendable { public let pid: pid_t; let plan: [Part], files: [String], page: String?, doing: Once?, unsure: [Once] }

    /// The step a call is, if doing it twice could do harm. Never with what is typed: that isn't kept.
    func onceOnly(_ call: Cloud.Call, risky: Bool) -> Once? {
        guard risky || call.name == "click" else { return nil }
        func named(_ k: String) -> String { call.int(k).flatMap { controls[$0] }.map { $0.label.hasPrefix(Screen.noName) ? "" : Secret.sifted($0.leaf) } ?? "" }
        switch call.name {
        case "press": return Once(does: "press", name: named("id"), sends: true)
        case "click": return Once(does: "click", name: Secret.sifted(call.string("what") ?? ""), sends: true)
        case "keys":
            let k = call.string("keys").flatMap(KeyCombo.canonical) ?? ""
            return Once(does: "keys", name: k, sends: k.isEmpty || k.contains("return") || k.contains("enter") || k == "cmd+shift+d" || Policy.spaceKeys.contains(k))
        case "type", "paste": return Once(does: "type", name: named("id"), sends: call.bool("submit") || call.string("text")?.contains(where: \.isNewline) == true)
        case "email": return Once(does: "email", name: "", sends: true)
        case "drag": return Once(does: "drag", name: named("from"), sends: false)
        default: return nil
        }
    }
    /// A step that may have happened already, before LordMouse closed: only the person can say whether to do it a second time. A yes
    /// settles it for good. Where LordMouse goes ahead, it is done unless either of the two is something it asks about there. After a no nobody knows yet, so it is asked about again should it come up again. Nil: go ahead.
    func askAgain(_ now: Once, _ pid: pid_t) async -> Done? {
        guard let was = now.like(unsure) else { return nil }
        let detail = was == now ? now.step.text : was.step.text + "\n" + now.step.text
        func matters(_ o: Once) -> Bool {
            if let why = Risk.reason(Control(role: "Button", label: o.name), request: ""), Policy.mustAsk(why) { return true }
            return Policy.level == .sending && o.sends && ["keys", "type"].contains(o.does)
        }
        if Policy.goesAhead, !matters(now), !matters(was) { unsure.removeAll { $0 == was }; return nil }
        guard await confirm(.init(Said("Do this now, though it may be done already"), app: Self.name(pid), frame: .zero, detail: detail)) else {
            if Task.isCancelled || toldMore { return cancelled() }
            return Done(text: "The user said not to do this now. It may have been done before LordMouse closed, or not: look on screen whether it was, and never say it was unless you see it. Don't do it another way or without asking. Go on with what comes after it, if that doesn't need it.", outcome: .nothingChanged("Left that step out."))
        }
        if toldMore { return Self.overtaken }
        unsure.removeAll { $0 == was }
        return nil
    }
    /// Tells how far it has got. `doing`: a step that is about to be done, told before it is.
    func tell(_ doing: Once?, _ pid: pid_t? = nil) async {
        let pid = pid ?? toldAt; toldAt = pid
        guard let onProgress else { return }
        if doing == nil, !PrivateWindows.hides(nil, pid: pid), let app = NSRunningApplication(processIdentifier: pid), PrivateWindows.opensWebsites(app), let u = OpenTabs.page(pid) { page = u.absoluteString }
        await onProgress(Progress(pid: pid, plan: plan, files: made, page: page, doing: doing, unsure: unsure))
    }
}
