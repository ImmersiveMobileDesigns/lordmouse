import CryptoKit
import Foundation
import Network
import Security
import Testing
@testable import LordMouseCore

/// A relay that is only a small server on this Mac. It says it is ready, and answers a ping, or not.
private final class PretendRelay: @unchecked Sendable {
    private let queue = DispatchQueue(label: "pretend relay"), lock = NSLock()
    private var listener: NWListener!, lines: [NWConnection] = [], heard: [String] = []
    let answers: Bool
    var count: Int { lock.withLock { lines.count } }
    var said: [String] { lock.withLock { heard } }
    var url: String { "ws://127.0.0.1:\(listener.port?.rawValue ?? 0)/" }

    init(answers: Bool) throws {
        self.answers = answers
        let p = NWParameters.tcp
        p.defaultProtocolStack.applicationProtocols.insert(NWProtocolWebSocket.Options(), at: 0)
        p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: p)
        let up = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { up.signal() } }
        listener.newConnectionHandler = { [weak self] c in
            guard let self else { c.cancel(); return }
            lock.withLock { self.lines.append(c) }
            c.start(queue: queue); say(#"{"relay":"ready"}"#, c); read(c)
        }
        listener.start(queue: queue)
        _ = up.wait(timeout: .now() + 5)
    }
    private func say(_ s: String, _ c: NWConnection) {
        c.send(content: Data(s.utf8), contentContext: .init(identifier: "text", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)]), completion: .idempotent)
    }
    private func read(_ c: NWConnection) {
        c.receiveMessage { [weak self] d, _, _, e in
            guard let self, e == nil, let d else { return }
            let s = String(decoding: d, as: UTF8.self)
            lock.withLock { self.heard.append(s) }
            if s == "ping", answers { say("pong", c) }
            read(c)
        }
    }
    func hangUp() { lock.withLock { lines }.forEach { $0.forceCancel() } }
    func stop() { hangUp(); listener.cancel() }
}

@Suite(.serialized) struct RelayLineTests {
    let p = Relay.Pairing.fresh()
    func soon(_ seconds: Double = 5, _ done: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds * 50) { if done() { return true }; try? await Task.sleep(for: .milliseconds(20)) }
        return done()
    }
    private func mac(_ server: PretendRelay) -> Relay {
        let r = Relay(pairing: p), p = p
        r.read = { .found(p) }; r.at = server.url
        r.pace = .init(ping: 0.2, answer: 0.3, soon: 0.3, held: 60, keychain: 0.1)
        return r
    }

    @Test func aRelayThatStopsAnsweringIsNoticed() async throws {
        let dead = try PretendRelay(answers: false), alive = try PretendRelay(answers: true)
        let a = mac(dead), b = mac(alive)
        b.pace.answer = 10                                            // its answer may be slow while the other tests run
        a.start(); b.start()
        #expect(await soon(20) { dead.count >= 2 && alive.said.contains("ping") }, "connected again")
        #expect(alive.count == 1 && alive.said.contains("ping"), "one that answers is left alone")
        a.stop(); b.stop(); dead.stop(); alive.stop()
    }

    @Test func afterSleepItLooksAtOnce() async throws {
        let s = try PretendRelay(answers: false), r = mac(s)
        r.pace.ping = 60                                              // the next ping would be far off
        r.start()
        #expect(await soon { s.count == 1 && s.said.count == 1 })
        r.lookAgain()
        #expect(await soon { s.count == 2 })
        r.stop(); s.stop()
        try? await Task.sleep(for: .milliseconds(1300))
        #expect(s.count == 2, "off is off")
    }

    @Test func aCodeThatCannotBeReadIsTriedAgain() async throws {
        let s = try PretendRelay(answers: true), r = mac(s), p = p
        nonisolated(unsafe) var tries = 0, links: [Relay.Link] = []
        r.onLink = { links.append($0) }
        r.read = { tries += 1; return tries < 3 ? .unreadable : .found(p) }
        r.start()
        #expect(await soon { s.count == 1 } && tries == 3 && links.contains(.unreadable))
        #expect(await soon { links.last == .ready })
        r.stop()
        // The person said no: macOS isn't made to ask again until they look at their phones.
        tries = 0; r.read = { tries += 1; return tries == 1 ? .refused : .found(p) }
        r.start(); try? await Task.sleep(for: .milliseconds(400))
        #expect(tries == 1 && s.count == 1)
        r.readAgain()
        #expect(await soon { s.count == 2 } && tries == 2)
        r.readAgain(); try? await Task.sleep(for: .milliseconds(100))
        #expect(tries == 2, "it has the code now")
        r.stop(); s.stop()
    }

    @Test func aConnectionThatHeldWasAGoodOne() {
        let now = Date(); var l = Relay.Line(began: now, heard: now)
        #expect((0..<8).map { _ in l.wait(held: 20, now: now.addingTimeInterval(5)) } == [1, 2, 4, 8, 16, 32, 60, 60])
        #expect(l.wait(held: 20, now: now.addingTimeInterval(21)) == 1 && l.wait(held: 20, now: now.addingTimeInterval(5)) == 2)
    }

    @Test func aNewCodeIsMadeOnlyWhenThereIsNone() {
        var saved = 0
        func now(_ k: Relay.Kept, saves: Bool = true) -> Relay.Kept { Relay.current({ k }, { _ in saved += 1; return saves }) }
        #expect(now(.found(p)).pairing?.room == p.room && now(.unreadable).pairing == nil && now(.refused).pairing == nil && saved == 0)
        #expect(now(.missing).pairing != nil && saved == 1)
        #expect(now(.missing, saves: false).pairing == nil, "one that can't be kept is no code")
        // Which answers of the Keychain mean what.
        func means(_ s: OSStatus, _ d: Data? = nil) -> String { switch Relay.Kept(s, d) { case .found: "found"; case .missing: "missing"; case .unreadable: "unreadable"; case .refused: "refused" } }
        #expect(means(errSecSuccess, Relay.encode(p)) == "found" && means(errSecItemNotFound) == "missing" && means(errSecSuccess, Data()) == "missing")
        #expect(means(errSecInteractionNotAllowed) == "unreadable" && means(errSecNotAvailable) == "unreadable" && means(errSecUserCanceled) == "refused" && means(errSecAuthFailed) == "refused")
        #expect(Relay.decode(Relay.encode(p))?.room == p.room)
    }
}

extension RelayTests {
    @Test func aPhotoOfTheCodeCannotKeepAsking() {
        with {
            let mac = Mac(p), new = P256.KeyAgreement.PrivateKey().publicKey.x963Representation
            func asks(_ id: String, _ after: Int64 = 0) -> Bool { let n = mac.asked.count; mac.relay.got(hello(id, new, after: after)); return mac.asked.count > n }
            func no(_ id: String) -> Bool { mac.relay.deny(.init(id: id, name: "Phone", pub: new)) }
            for i in 1...3 { #expect(asks("phone-a\(i)")) }
            #expect(!asks("phone-a4"), "three wait already")
            for i in 1...3 { #expect(!no("phone-a\(i)")) }
            #expect(!no("phone-a1") && !no("phone-never"), "only a phone that waits can be turned down")
            #expect(asks("phone-a4", 1) && !no("phone-a4") && asks("phone-a5", 1) && no("phone-a5"), "the fifth in a row is one too many")
            #expect(!asks("phone-a6", 2))
            mac.relay.askAgain()
            #expect(asks("phone-a6", 3), "until the person looks at their phones")
            // Only a phone that waits can be let in, and with the key it asked with.
            let other = P256.KeyAgreement.PrivateKey().publicKey.x963Representation
            #expect(!mac.relay.approve(.init(id: "phone-gone", name: "Phone", pub: new)) && !mac.relay.approve(.init(id: "phone-a6", name: "Phone", pub: other)))
            #expect(Relay.phones.map(\.id) == [id])
        }
    }

    @Test func namesOfPhonesAreShownPlainly() {
        #expect(Relay.tidy("  Sam’s\niPhone\u{202E} ") == "Sam’s iPhone")
        #expect(Relay.tidy("Mac” control this Mac? “") == "Mac control this Mac?")
        #expect(Relay.tidy("\u{200B}\n") == "A phone" && Relay.tidy(nil) == "A phone")
        #expect(Relay.tidy(String(repeating: "é", count: 99)).count == 40)
        #expect(Relay.tidy("typed") == "A phone", "that would be the person at the Mac")
    }
}
