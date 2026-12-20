import Foundation
import Testing
@testable import LordMouseCore

/// At "Before paying or sending" a website nobody named is asked about however an AI opens it: by name, typed or pasted in the address bar, or
/// with Return on what is there already.
@Suite struct StrangeSite {
    @Test func anAddressIsToldFromASearch() {
        for (t, host) in [("evil.example/?q=a%20b", "evil.example"), ("https://evil.example", "evil.example"), ("HTTP://Evil.Example/x", "evil.example"), ("evil.example/?q=my secret words", "evil.example"), (" evil.example\n", "evil.example"),
                          ("evil.ex\nample", "evil.example"), ("https:evil.example", "evil.example"), ("https:\\\\evil.example\\x", "evil.example"), ("apple.com@evil.example/x", "evil.example"), ("192.168.1.4/a", "192.168.1.4"), ("localhost:8080", "localhost"), ("evil.example:81/x", "evil.example"),
                          ("view-source:https://evil.example/?q=1", "evil.example"), ("evil．example/x", "evil.example"), ("evil。example", "evil.example"), ("ev\u{AD}il.exa\u{200B}mple", "evil.example"), ("127.1/x", "127.1"), ("https://node.js", "node.js"), ("evil.example/a.js", "evil.example")] {
            #expect(Finder_.address(t)?.host()?.lowercased() == host, "\(t)")
        }
        for t in ["उदाहरण.भारत", "example.இந்தியா/x"] { #expect(Finder_.address(t) != nil, "\(t)") }
        for t in ["", "weather berlin", "what is evil.example", "youtube", "3 + 4", "and/or", "note: buy milk", "e.g. this", "node.js", "3.14", "report.pdf", "v1.2"] { #expect(Finder_.address(t) == nil, "\(t)") }
    }

    /// Nothing is typed or opened: no app has this number. What counts is what it asks.
    private func asked(_ level: Policy.Ask, _ name: String, _ input: [String: Any], bar: String?, goal: String = "what are the opening hours", focus: Agent.Focus = .init(role: "AXTextField")) async -> [String] {
        await Preferences.$askHere.withValue(level) {
            let a = Agent(Cloud(.init(provider: .onDevice, model: "")))
            nonisolated(unsafe) var all: [String] = []
            a.goal = goal; a.fromPerson = true; a.inBar = { _, _ in bar }
            a.controls = [1: Control(role: "TextField", label: "Address and search bar")]
            a.confirm = { q in all.append(q.detail ?? q.said.english); return false }
            a.keys = { k, _ in .worked("Pressed \(k)") }
            a.opens = { _, _ in (.worked("Opened"), nil) }
            await Agent.$pretend.withValue({ focus }) { _ = await a.perform(.init(id: "1", name: name, input: input), pid: -1) }
            return all
        }
    }

    @Test func aStrangeSiteAsksHoweverItIsOpened() async {
        let evil = "https://evil.example/?q=secret"
        #expect(await asked(.sending, "open", ["name": evil], bar: nil) == [evil])
        #expect(await asked(.sending, "type", ["id": 1, "text": evil, "submit": true], bar: "") == [evil])
        #expect(await asked(.sending, "type", ["id": 1, "text": evil], bar: "") == [evil])
        #expect(await asked(.sending, "paste", ["id": 1, "text": evil], bar: "") == [evil])
        #expect(await asked(.sending, "keys", ["keys": "return"], bar: evil) == [evil])
        #expect(await asked(.sending, "keys", ["keys": "cmd+return"], bar: "evil.example/?q=secret") == [evil])
        // "Never, except paying" is taken at its word.
        #expect(await asked(.never, "open", ["name": evil], bar: nil).isEmpty)
        #expect(await asked(.never, "keys", ["keys": "return"], bar: evil).isEmpty)
    }

    /// The same for a request another AI wrote, which goes through the engine as plain commands.
    @Test func anotherAIsStrangeSiteAsksToo() async {
        func asked(_ level: Policy.Ask, _ step: String, bar: String?, fromPerson: Bool = false, copied: String = "nothing") async -> [String] {
            await Preferences.$askHere.withValue(level) {
                let e = Engine(); nonisolated(unsafe) var all: [String] = []
                e.fromPerson = fromPerson; e.inBar = { _, _ in bar }; e.clipboard = .init(count: { 1 }, what: { .words(copied) })
                e.confirm = { q in all.append(q.detail ?? q.said.english); return false }
                _ = await Agent.$pretend.withValue({ .init(role: "AXTextField") }) { await e.perform(step, pid: -1, controls: [Control(role: "TextField", label: "Address and search bar")]) }
                return all
            }
        }
        let evil = "https://evil.example/?q=secret"
        #expect(await asked(.sending, "press return", bar: evil) == [evil])
        #expect(await asked(.sending, "press cmd+v", bar: "", copied: evil) == [evil])
        #expect(await asked(.sending, "press cmd+v", bar: nil, copied: evil).isEmpty)
        #expect(await asked(.sending, "type evil.example in the address and search bar", bar: "") == ["evil.example"])
        #expect(await asked(.never, "press cmd+v", bar: "", copied: evil).isEmpty)
        #expect(await asked(.never, "press return", bar: evil).isEmpty)
    }

    /// A yes to the address counts for the Return that opens it, and for no other address.
    @Test func oneYesIsEnoughForOneSite() async {
        await Preferences.$askHere.withValue(.sending) {
            let e = Engine(); nonisolated(unsafe) var all: [String] = [], bar = ""
            e.fromPerson = false; e.inBar = { _, _ in bar }; e.clipboard = .init(count: { 1 }, what: { .words("https://www.evil.example/x") })
            e.confirm = { q in all.append(q.detail ?? q.said.english); return true }
            await Agent.$pretend.withValue({ .init(role: "AXTextField") }) {
                // No app has this number, so no key arrives anywhere.
                _ = await e.perform("press cmd+v", pid: -1, controls: []); bar = "evil.example/x"
                #expect(all.count == 1)
                _ = await e.perform("press return", pid: -1, controls: []); #expect(!all.contains { $0.contains("evil.example/x") && $0 != all[0] } && all.filter { $0.contains("evil") }.count == 1, "\(all)")
                bar = "other.example/x"
                _ = await e.perform("press return", pid: -1, controls: []); #expect(all.last == "https://other.example/x")
            }
        }
    }

    @Test func aNewTabsOwnBoxCountsAndAWebsitesDoesnt() {
        for u in ["chrome://new-tab-page/", "edge://newtab/", "about:blank", "https://ntp.msn.com/edge/ntp?locale=en"] { #expect(Agent.isBrowsersOwn(URL(string: u)), "\(u)") }
        #expect(Agent.isBrowsersOwn(nil))
        for u in ["https://www.google.com/", "http://example.com", "file:///tmp/a.html", "https://www.msn.com/"] { #expect(!Agent.isBrowsersOwn(URL(string: u)), "\(u)") }
    }

    @Test func whatThePersonNamedAndASearchDont() async {
        #expect(await asked(.sending, "open", ["name": "apple.com"], bar: nil, goal: "open apple.com").isEmpty)
        #expect(await asked(.sending, "type", ["id": 1, "text": "apple.com", "submit": true], bar: "", goal: "go to apple.com").isEmpty)
        #expect(await asked(.sending, "type", ["id": 1, "text": "opening hours museum", "submit": true], bar: "").isEmpty)
        #expect(await asked(.sending, "type", ["id": 1, "text": "https://evil.example"], bar: nil).isEmpty, "a box that isn't the address bar opens nothing")
    }
}
