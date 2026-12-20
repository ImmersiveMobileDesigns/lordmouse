import CryptoKit
import Foundation
import Testing
@testable import LordMouseCore

/// Paired phones and the newest times are in UserDefaults, so these run one at a time and put things back. Nothing connects.
@Suite(.serialized) struct RelayTests {
    let p = Relay.Pairing.fresh(), id = "paired-phone", mine = P256.KeyAgreement.PrivateKey()
    var pub: Data { mine.publicKey.x963Representation }

    func with(_ body: () throws -> Void) rethrows {
        let keys = ["phone.devices", "phone.newest"], was = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (k, v) in zip(keys, was) { UserDefaults.standard.set(v, forKey: k) } }
        Relay.phones = [.init(id: id, name: "Phone", pub: pub, seen: Date())]; UserDefaults.standard.removeObject(forKey: "phone.newest")
        try body()
    }
    func text(_ o: [String: Any]) -> String { String(data: try! JSONSerialization.data(withJSONObject: o), encoding: .utf8)! }
    /// What the paired phone sends, `after` milliseconds from now.
    func message(_ request: String, after: Int64 = 0) -> String {
        var o = Relay.seal(["t": "do", "request": request, "ts": Relay.now() + after], with: Relay.deviceKey(p, id, pub)!, Relay.aad(p, "p2m", id))!
        o["d"] = id; return text(o)
    }
    /// What anyone who has seen the QR code can send.
    func hello(_ id: String, _ pub: Data, after: Int64 = 0) -> String {
        var o = Relay.seal(["device": id, "name": "Phone", "pub": Relay.b64(pub), "ts": Relay.now() + after], with: p.key, Relay.aad(p, "hello", ""))!
        o["h"] = 1; return text(o)
    }
    final class Mac: @unchecked Sendable {
        let relay: Relay; var done: [String] = [], asked: [String] = [], sent: [String] = []
        init(_ p: Relay.Pairing) {
            relay = Relay(pairing: p)
            relay.onMessage = { _, m in self.done.append(m["request"] as? String ?? "") }
            relay.onHello = { self.asked.append($0.id) }
            relay.posted = { self.sent.append($0) }
        }
    }

    @Test func anOldMessageNeverCountsAgainEvenAfterARestart() {
        with {
            let before = Mac(p), old = message("press Send"), newer = message("open Notes", after: 5)
            before.relay.got(old); before.relay.got(old)
            #expect(before.done == ["press Send"])
            let after = Mac(p)                                       // LordMouse was quit and opened again
            after.relay.got(old)
            #expect(after.done.isEmpty)
            after.relay.got(newer); after.relay.got(old)
            #expect(after.done == ["open Notes"])
        }
    }

    /// Remove is pressed on the main thread while a phone's message, on another one, notes that the phone was seen.
    @Test func aRemovedPhoneStaysRemoved() {
        with {
            let ids = (0..<60).map { "phone-\($0)" }
            Relay.phones = ids.map { .init(id: $0, name: "Phone", pub: pub, seen: Date()) }
            DispatchQueue.concurrentPerform(iterations: ids.count) { Relay.forget(ids[$0]) }
            #expect(Relay.phones.isEmpty)
            for _ in 0..<40 {
                Relay.phones = [.init(id: id, name: "Phone", pub: pub, seen: .distantPast)]
                let mac = Mac(p), m = message("open Notes")
                DispatchQueue.concurrentPerform(iterations: 2) { if $0 == 0 { mac.relay.got(m) } else { Relay.forget(id) } }
                #expect(Relay.phones.isEmpty)
            }
        }
    }

    /// Whoever hears that the phones changed may look at them, and change them again.
    @Test func thePhonesCanBeAskedForAndChangedWhenTheyChange() {
        with {
            nonisolated(unsafe) var seen: [Int] = []
            let one = id
            let o = NotificationCenter.default.addObserver(forName: .phonesChanged, object: nil, queue: nil) { _ in
                seen.append(Relay.phones.count)
                if Relay.phones.count == 1, seen.count == 1 { Relay.forget(one) }
            }
            defer { NotificationCenter.default.removeObserver(o) }
            let mac = Mac(p)
            Relay.phones = [.init(id: id, name: "Phone", pub: pub, seen: .distantPast)]
            #expect(seen == [1, 0])
            Relay.phones = [.init(id: id, name: "Phone", pub: pub, seen: .distantPast)]
            mac.relay.got(message("open Notes"))
            #expect(abs(Relay.phones.first?.seen?.timeIntervalSinceNow ?? 9999) < 60 && mac.done == ["open Notes"])
        }
    }

    @Test func aPhotoOfTheCodeCannotKeepAPairedPhoneOut() {
        with {
            let mac = Mac(p), almost = Relay.window - 1000
            mac.relay.got(hello(id, P256.KeyAgreement.PrivateKey().publicKey.x963Representation, after: almost))      // its ID, someone else's key
            #expect(mac.sent.isEmpty)
            mac.relay.got(hello(id, pub, after: almost))             // even with its own public key, which is no secret
            let sent = mac.sent.count
            mac.relay.got(message("open Notes"))
            #expect(mac.done == ["open Notes"])
            mac.relay.got(hello(id, pub, after: 10))                 // and when the phone connects again, it's welcomed
            #expect(mac.sent.count == sent + 1 && mac.asked.isEmpty)
        }
    }

    @Test func aHelloIsAskedAboutOnce() {
        with {
            let mac = Mac(p), new = P256.KeyAgreement.PrivateKey().publicKey.x963Representation, h = hello("a-new-phone", new)
            mac.relay.got(h)
            #expect(mac.asked == ["a-new-phone"])
            mac.relay.deny(.init(id: "a-new-phone", name: "Phone", pub: new))
            mac.relay.got(h)                                         // the same hello, played back
            #expect(mac.asked == ["a-new-phone"])
            mac.relay.got(hello("a-new-phone", new, after: 5))       // the person tries again
            #expect(mac.asked.count == 2)
            mac.relay.got(hello("late-phone-1", new, after: -Relay.window - 1000))
            #expect(mac.asked.count == 2)                            // too old
        }
    }

    @Test func aPhotoOfTheCodeDoesNotHoldWhatTheRelayAsksFor() {
        with {
            #expect(p.proven && p.room.count == 43)                  // the relay knows a new room by its length
            let code = Relay.link(p, name: "Mac").absoluteString, mine = Relay.pass(p.mac), phone = Relay.pass(p, id, pub)!
            #expect(Relay.address(p).hasSuffix("/\(p.room)?role=mac&pass=\(mine)"))
            #expect(code.contains(p.room) && !code.contains(mine) && !code.contains(phone))
            #expect(Relay.list(p) == #"{"phones":["\#(Relay.hash(phone))"]}"#)      // only the hash, in the form the relay looks for
            // The keys that seal messages are others, so the relay can't read anything with what it's shown.
            #expect(Relay.deviceKey(p, id, pub)!.withUnsafeBytes { Relay.b64(Data($0)) } != phone)
            Relay.phones = []
            #expect(Relay.list(p) == #"{"phones":[]}"#)              // a removed phone loses its place
        }
    }

    @Test func aCodeFromTheFirstVersionStillWorks() {
        let old = Relay.Pairing(room: Relay.b64(Data((0..<18).map { _ in UInt8.random(in: 0...255) })), key: p.key, mac: p.mac)
        #expect(!old.proven && old.room.count == 24 && Relay.address(old).hasSuffix("/\(old.room)?role=mac"))
    }

    /// Made with docs/phone/app.js's own steps, so the page, the iPhone app and the Mac make the same passes.
    @Test func thePassesMatchTheWebPage() throws {
        let mac = try P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 1, count: 32)), phone = try P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 2, count: 32))
        let q = Relay.Pairing(room: "room-room-room-room-room", key: p.key, mac: mac)
        #expect(Relay.pass(q, "a-test-phone", phone.publicKey.x963Representation) == "JqI3d0VwaH-cVG6kaMoW7Wi_vJeBPugEFhHmx0XBcx4")
        #expect(Relay.hash("JqI3d0VwaH-cVG6kaMoW7Wi_vJeBPugEFhHmx0XBcx4") == "H-qL9cQzMZ0DDZlKBskQrRSln_-3jhKtKdgMytBLrRM")
    }

    @Test func theNewestTimeIsKeptForPairedPhones() {
        let w = Relay.window, now: Int64 = 1_800_000_000_000; var newest: [String: Int64] = [:]
        func new(_ ts: Int64, _ id: String = "a", now n: Int64? = nil) -> Bool { Relay.isNew(ts, from: id, &newest, now: n ?? now, paired: ["a"]) }
        #expect(new(now) && !new(now) && !new(now - 1) && new(now + 1))
        #expect(!new(now + w) && !new(now - w))                      // too far from this Mac's clock
        #expect(new(now, "gone") && newest.count == 2)
        #expect(new(now + 2 * w, now: now + 2 * w) && newest == ["a": now + 2 * w])      // a removed phone's is dropped once it can't matter
        // The Mac's clock was a year ahead and is put right: the phone works at once, and what it sent before still doesn't count.
        newest = ["a": now + 365 * 86_400_000]
        #expect(!new(now - 1) && new(now + 1))
    }
}
