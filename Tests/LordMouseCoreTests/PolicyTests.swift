import Testing
import Foundation
@testable import LordMouseCore

/// Settings live in UserDefaults, so these run one at a time and put things back.
@Suite(.serialized) struct PolicyTests {
    func with(_ ask: Policy.Ask, _ body: () -> Void) {
        let was = Preferences.ask
        Preferences.ask = ask; body(); Preferences.ask = was
    }

    @Test func askLevels() {
        with(.risky) {
            #expect(Policy.mustAsk("delete"))
            #expect(!Policy.mustAsk(nil))
            #expect(Policy.mustAsk(keys: "cmd+q"))
            #expect(!Policy.mustAsk(keys: "cmd+t"))
        }
        with(.everything) {
            #expect(Policy.mustAsk(nil))
            #expect(Policy.mustAsk(keys: "cmd+t"))
        }
        with(.never) {
            #expect(!Policy.mustAsk("delete"))
            #expect(!Policy.mustAsk("send"))
            #expect(Policy.mustAsk("pay"))        // money always asks
            #expect(Policy.mustAsk("quit"))
            #expect(Policy.mustAsk(keys: "cmd+q"))
            #expect(Policy.mustAsk(keys: "cmd+w"))
            #expect(!Policy.mustAsk(keys: "cmd+t"))
        }
    }

    @Test func neverLocksOrLogsOut() {
        #expect(Policy.forbidden(c("Lock Screen", "MenuItem")) != nil)
        #expect(Policy.forbidden(c("Apple > Log Out Alex…", "MenuItem")) != nil)
        #expect(Policy.forbidden(c("Force Quit…", "MenuItem")) != nil)
        #expect(Policy.forbidden(c("Logout")) != nil)
        #expect(Policy.forbidden(c("Log In")) == nil)
        #expect(Policy.forbidden(c("Quit")) == nil)
        #expect(Policy.isForbidden(keys: "ctrl+cmd+q"))
        #expect(Policy.isForbidden(keys: "cmd+opt+esc"))
    }

    @Test func keysHaveOneSpelling() {
        #expect(KeyCombo.canonical("cmd+opt+shift+delete") == "opt+shift+cmd+delete")
        #expect(KeyCombo.canonical("shift+opt+cmd+delete") == "opt+shift+cmd+delete")
        #expect(KeyCombo.canonical("Option+Shift+Command+Backspace") == "opt+shift+cmd+delete")
        #expect(KeyCombo.canonical("Shift + CMD + t") == "shift+cmd+t")
        #expect(KeyCombo.canonical("return") == "return")
        #expect(KeyCombo.canonical("cmd+cmd+q") == nil)           // the same modifier twice
        #expect(KeyCombo.canonical("fn+cmd+q") == nil)            // a modifier LordMouse doesn't send
        #expect(KeyCombo.canonical("cmd+") == nil)
        #expect(KeyCombo.canonical("cmd") == nil)
        #expect(KeyCombo.canonical("") == nil)
    }

    /// Every way of writing a risky combination asks, and every way of writing a forbidden one is refused.
    @Test func keyOrderCantGetRoundTheLists() {
        func orders(_ combo: String) -> [String] {
            var parts = combo.split(separator: "+").map(String.init)
            let key = parts.removeLast()
            func permute(_ a: [String]) -> [[String]] { a.count <= 1 ? [a] : a.indices.flatMap { i in permute(Array(a[..<i] + a[(i + 1)...])).map { [a[i]] + $0 } } }
            return permute(parts).map { ($0 + [key]).joined(separator: "+") }
        }
        for level in Policy.Ask.allCases {
            with(level) {
                for combo in ["cmd+q", "cmd+w", "cmd+opt+w", "cmd+shift+w", "cmd+opt+q", "cmd+delete", "cmd+shift+delete", "cmd+opt+shift+delete"] {
                    for o in orders(combo) { #expect(Policy.mustAsk(keys: o), "\(o) at \(level)") }
                }
            }
        }
        for combo in ["ctrl+cmd+q", "cmd+shift+q", "cmd+opt+shift+q", "cmd+opt+esc", "cmd+opt+shift+esc"] {
            for o in orders(combo) { #expect(Policy.isForbidden(keys: o), "\(o)") }
        }
        #expect(Policy.mustAsk(keys: "cmd+cmd+q"))                // can't be pressed, and never counted as safe
        if case .key(let k) = Language.instant("press option shift command backspace") { #expect(Policy.mustAsk(keys: k)) }
        else { Issue.record("\"press option shift command backspace\" should be a key press") }
    }

    @Test func sendingKeysAskWhicheverPathPressesThem() {
        with(.risky) {
            #expect(Policy.mustAsk(keys: "return"))                         // sends a message
            #expect(!Policy.mustAsk(keys: "return", inSearchField: true))   // only searches
            #expect(Policy.mustAsk(keys: "enter"))
            #expect(Policy.mustAsk(keys: "cmd+return"))
            #expect(Policy.mustAsk(keys: "ctrl+return"))
            #expect(Policy.mustAsk(keys: "shift+cmd+d"))                    // Send in Mail
            #expect(Policy.mustAsk(keys: "cmd+backspace"))
            #expect(!Policy.mustAsk(keys: "cmd+t"))
            #expect(!Policy.mustAsk(keys: "tab"))
            #expect(!Policy.mustAsk(keys: "down"))
        }
        with(.never) {
            #expect(!Policy.mustAsk(keys: "return"))
            #expect(!Policy.mustAsk(keys: "cmd+return"))
            #expect(Policy.mustAsk(keys: "opt+cmd+q"))                      // quitting always asks
        }
    }

    @Test func websitesTheUserDidntNameAsk() {
        func url(_ s: String) -> URL { URL(string: s)! }
        #expect(Policy.webNeedsOK(url("https://evil.example/c?d=secret"), goal: "find a flight to Rome"))
        #expect(!Policy.webNeedsOK(url("https://apple.com"), goal: "open apple.com"))
        #expect(!Policy.webNeedsOK(url("https://www.apple.com"), goal: "go to apple dot com"))
        #expect(Policy.webNeedsOK(url("https://apple.com/iphone"), goal: "open apple.com"))
        #expect(!Policy.webNeedsOK(url("https://apple.com/iphone"), goal: "open apple.com/iphone"))
        #expect(Policy.webNeedsOK(url("https://example.com/?q=my%20notes"), goal: "open example.com"))
        #expect(Policy.webNeedsOK(url("https://apple.com.evil.example"), goal: "open apple.com"))
        #expect(Policy.webNeedsOK(url("https://le.com"), goal: "open apple.com"))            // part of a name the user said isn't that name
        #expect(!Policy.webNeedsOK(url("https://apple.com"), goal: "check www.apple.com for the new phone"))
    }

    @Test func blockedSites() {
        let was = Preferences.blockedSites
        Preferences.blockedSites = ["bank.com", "mail.example.org"]
        #expect(Policy.blockedSite("bank.com") == "bank.com")
        #expect(Policy.blockedSite("www.bank.com") == "bank.com")
        #expect(Policy.blockedSite("online.BANK.com") == "bank.com")
        #expect(Policy.blockedSite("notbank.com") == nil)
        #expect(Policy.blockedSite("example.org") == nil)
        #expect(Policy.refusal(url: URL(string: "https://secure.bank.com/login")!) != nil)
        #expect(Policy.refusal(url: URL(string: "https://apple.com")!) == nil)
        Preferences.blockedSites = was
    }

    @Test func passwordAppsStartBlocked() {
        let d = UserDefaults.standard, was = d.object(forKey: "apps.blocked")
        d.removeObject(forKey: "apps.blocked")
        #expect(Preferences.blockedApps.contains("com.apple.Passwords"))
        #expect(Preferences.blockedApps.contains("com.1password.1password"))
        d.set(was, forKey: "apps.blocked")
    }

    @Test func newCommands() {
        #expect(Language.instant("undo") == .key("cmd+z"))
        #expect(Language.instant("Undo that.") == .key("cmd+z"))
        #expect(Language.instant("select all") == .key("cmd+a"))
        #expect(Language.instant("take a screenshot") == .screenshot)
        #expect(Language.instant("screenshot of this window") == .screenshot)
        #expect(Language.instant("double click the Report folder") == .click(target: "Report folder", how: "double"))
        #expect(Language.instant("right-click on Downloads") == .click(target: "Downloads", how: "right"))
        #expect(Language.instant("click Save") == nil)
        #expect(Language.instant("remember that my team is called Design") == .remember("my team is called Design", here: false))
        #expect(Language.instant("In this app, remember that invoices go in the Paid folder") == .remember("invoices go in the Paid folder", here: true))
        #expect(Language.instant("remember to buy milk") == nil)          // that's for Reminders, not LordMouse
        #expect(Language.instant("forget everything") == .forgetAll)
        #expect(Language.steps("remember that I like tea and then biscuits") == ["remember that I like tea and then biscuits"])
    }

    @Test func memoryGoesToTheAIOnlyWhenThere() {
        let was = (Memory.instructions, Memory.notes)
        Memory.reset()
        #expect(Memory.prompt(for: 0).isEmpty)
        Memory.instructions = "Write in British English."
        Memory.notes = [.init(text: "Invoices go in Paid", app: "com.apple.mail", appName: "Mail"), .init(text: "My name is Sam")]
        let p = Memory.prompt(for: 0)
        #expect(p.contains("British English"))
        #expect(p.contains("My name is Sam"))
        #expect(!p.contains("Invoices"))                                 // only in Mail
        Memory.instructions = was.0; Memory.notes = was.1
    }

    @Test func spending() {
        #expect(Spend.price(.claude, "claude-opus-5-5") == Spend.Price(input: 4, output: 20, cacheRead: 0.20))
        #expect(Spend.price(.claude, "claude-opus-5") == Spend.Price(input: 5, output: 25, cacheRead: 0.5))
        #expect(Spend.price(.openRouter, "anthropic/claude-sonnet-5-5")?.input == 2)
        #expect(Spend.price(.ollama, "llama4")?.input == 0)
        #expect(Spend.price(.openAI, "some-model") == nil)
        let cost = Spend.dollars(.init(input: 1_000_000, output: 100_000, cacheRead: 2_000_000, cacheWrite: 0), Spend.Price(input: 4, output: 20, cacheRead: 0.2))
        #expect(abs(cost - 6.4) < 0.0001)
    }
}
