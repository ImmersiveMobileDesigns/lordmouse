import AppKit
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
            #expect(!Policy.mustAsk("quit"))
            #expect(!Policy.mustAsk(keys: "cmd+q"))
            #expect(!Policy.mustAsk(keys: "cmd+w"))
            #expect(!Policy.mustAsk(keys: "cmd+t"))
        }
    }

    /// "Never, except paying": money asks and nothing else does, however a name says it.
    @Test func neverAsksOnlyBeforePaying() {
        func why(_ l: String) -> String? { Risk.reason(c(l), request: "") }
        with(.never) {
            #expect(Policy.goesAhead)
            for r in Policy.paying { #expect(Policy.mustAsk(r), "\(r)") }
            for r in Policy.ending.union(["send", "delete", "trash", "submit", "post", "sign out", "install"]) { #expect(!Policy.mustAsk(r), "\(r)") }
            for l in ["Pay now", "Buy Now", "Place order", "Checkout", "Delete and pay", "Quit and buy", "Close window and pay", "Upgrade and quit", "End task and pay", "Start Free Trial", "Jetzt kaufen",
                      "Submit Payment", "Confirm payment", "Confirm and make payment", "Review and submit payment", "Make a payment", "Complete payment", "Send payment", "Process Payment", "Schedule payment", "Send money", "Add money", "Transfer funds", "Renew subscription", "Start membership",
                      "Approve payment request", "Confirm payment request", "Authorize payment requests", "Restart membership", "Resume subscription", "Reactivate your membership", "Rejoin membership"] { #expect(Policy.mustAsk(why(l)), "\(l): \(why(l) ?? "-")") }
            for l in ["Send", "Delete", "Empty Trash", "Quit", "Close Window", "Shut down", "Uninstall", "Submit", "Don’t Save", "End task",
                      "Payment methods", "Continue to payment", "Payment history", "Payment confirmed", "Payment schedule", "View payment schedule", "Payment process", "Payments to approve", "Make default payment method", "Money", "Renew DHCP Lease", "Start",
                      "Send payment request", "Send payment link", "Restart subscription service", "Restart", "Resume", "Resume download"] { #expect(!Policy.mustAsk(why(l)), "\(l)") }
            for k in Policy.riskyKeys.union(["return", "delete"]) { #expect(!Policy.mustAsk(keys: k), "\(k)") }
            for a in Power.Act.allCases { for plainly in [true, false] { #expect(!Power.mustAsk(a, plainly: plainly), "\(a)") } }
            // From a link, a phone or a voice AI it isn't taken at its word.
            Policy.$unconfirmedLink.withValue(true) { #expect(!Policy.goesAhead && Policy.mustAsk("quit") && Policy.mustAsk(keys: "cmd+w") && Power.mustAsk(.restart, plainly: true)) }
            Run.$current.withValue(Run(phone: "p")) { #expect(!Policy.goesAhead && Policy.mustAsk("quit") && Policy.mustAsk(keys: "cmd+q")) }
        }
        // The other two ask about closing as before.
        for ask in [Policy.Ask.risky, .everything] { with(ask) {
            for k in Policy.closingKeys { #expect(Policy.mustAsk(keys: k), "\(k)") }
            for r in Policy.ending { #expect(Policy.mustAsk(r), "\(r)") }
            for a in [Power.Act.logOut, .shutDown, .restart] { #expect(Power.mustAsk(a, plainly: true), "\(a)") }
        } }
    }

    /// "Before paying or sending", which a new Mac starts with: money and what reaches others asks, and nothing else does.
    @Test func sendingAsksBeforeWhatReachesOthers() {
        func why(_ l: String, written: Bool = false) -> String? { Risk.reason(c(l), request: "", written: written) }
        with(.sending) {
            #expect(Policy.goesAhead && Policy.asksForSites)
            for r in Policy.paying.union(Policy.reaching) { #expect(Policy.mustAsk(r), "\(r)") }
            for r in Policy.ending.union(["delete", "trash", "sign out", "install", "replace"]) { #expect(!Policy.mustAsk(r), "\(r)") }
            for l in ["Send", "Send Later", "Quit and send", "Delete and pay", "Close window and send", "Post", "Reply all", "Submit", "Share", "Call", "Senden", "送信", "发送", "Pay now", "Senden und Tab schließen", "Enviar y cerrar ventana", "发送并关闭窗口", "Delete and post", "Remove then share"] { #expect(Policy.mustAsk(why(l)), "\(l)") }
            for l in ["Delete", "Empty Trash", "Quit", "Close Window", "Uninstall", "Don’t Save", "Reply", "Sent", "Delete post", "Delete this post", "Remove invite", "Tab schließen"] { #expect(!Policy.mustAsk(why(l)), "\(l)") }
            #expect(Policy.mustAsk(why("Reply", written: true)), "with words in the box it sends them")
            #expect(Policy.mustAsk(why("Approve and reply", written: true)) && Policy.mustAsk(why("确认回复", written: true)) && !Policy.mustAsk(why("Approve and reply")))
            #expect(Policy.mustAsk(why("Reply and delete", written: true)))
            for l in ["Delete comment", "Discard reply", "删除评论", "コメントを削除"] { #expect(!Policy.mustAsk(why(l, written: true)), "\(l)") }
            #expect(!Policy.mustAsk(nil))
            for k in ["return", "shift+return", "opt+return", "ctrl+m", "cmd+return", "ctrl+return", "shift+cmd+return", "cmd+shift+d", "space"] { #expect(Policy.mustAsk(keys: k), "\(k)") }
            #expect(!Policy.mustAsk(keys: "return", inSearchField: true) && !Policy.mustAsk(keys: "space", inTextField: true))
            #expect(Policy.mustAsk(keys: "cmd+return", inSearchField: true))
            for k in Policy.closingKeys.union(Policy.deleteKeys).union(["cmd+d", "cmd+t", "tab"]) { #expect(!Policy.mustAsk(keys: k), "\(k)") }
            for a in Power.Act.allCases { #expect(!Power.mustAsk(a, plainly: true), "\(a)") }
            // From a link or a phone it isn't taken at its word either.
            Policy.$unconfirmedLink.withValue(true) { #expect(!Policy.goesAhead && Policy.mustAsk("delete")) }
            Run.$current.withValue(Run(phone: "p")) { #expect(!Policy.goesAhead && Policy.mustAsk(keys: "cmd+w")) }
        }
        // An older LordMouse, or a word it doesn't know, gets the careful one.
        #expect(Policy.Ask(rawValue: "sending") == .sending && Policy.Ask.allCases.count == 4)
    }

    /// Any web page can hold a lordmouse:// link, so with "Never" a run that nobody said yes to still asks.
    @Test func anUnconfirmedLinkIsNeverBelowOnlyWhenItMatters() {
        with(.never) {
            Policy.$unconfirmedLink.withValue(true) {
                #expect(Policy.level == .risky)
                #expect(Preferences.ask == .never)        // the saved setting stays as it was
                #expect(Policy.mustAsk("send"))
                #expect(Policy.mustAsk("delete"))
                #expect(Policy.mustAsk("pay"))
                #expect(!Policy.mustAsk(nil))
                #expect(Policy.mustAsk(keys: "return"))
                #expect(Policy.mustAsk(keys: "cmd+return"))
                #expect(Policy.mustAsk(keys: "delete"))
                #expect(!Policy.mustAsk(keys: "return", inSearchField: true))
                #expect(!Policy.mustAsk(keys: "cmd+t"))
            }
            // Only that run: the next request asks as the person chose.
            #expect(Policy.level == .never)
            #expect(!Policy.mustAsk("send"))
            #expect(!Policy.mustAsk(keys: "return"))
        }
        // It only ever raises the level.
        for ask in [Policy.Ask.risky, .everything] {
            with(ask) { Policy.$unconfirmedLink.withValue(true) { #expect(Policy.level == ask) } }
        }
    }

    /// Live voice has only the voice AI's word for what the person said, so "Never" isn't enough for it.
    @Test func liveVoiceAsksEvenAtNever() async {
        let was = Preferences.ask
        Preferences.ask = .never
        defer { Preferences.ask = was }
        nonisolated(unsafe) var asked = 0, did = 0
        let seat = Live.Seat(-1, pictures: false), a = seat.agent
        a.offLimits = { _ in nil }; a.read = { _ in .init(controls: []) }
        a.hands = { _, _, _ in did += 1; return .worked("Pressed it") }; a.keys = { _, _ in did += 1; return .worked("Pressed it") }
        a.confirm = { _ in asked += 1; return false }
        a.controls[1] = Control(role: "Button", label: "Send", frame: CGRect(x: 10, y: 10, width: 80, height: 24))
        #expect(await seat.step(.init(id: "1", name: "press", input: ["id": 1]), words: "send it").halted)
        #expect(await seat.step(.init(id: "2", name: "keys", input: ["keys": "return"]), words: "send it").halted)
        #expect(asked == 2 && did == 0)
    }

    /// The same through the engine, in a task started inside the run, as the app starts one.
    @Test func anUnconfirmedLinkRunAsksBeforeItPressesOrTypes() async {
        let was = Preferences.ask
        defer { Preferences.ask = was }
        Preferences.ask = .never
        // No app has this number and nothing is behind these controls, so a step that got through would only fail.
        let send = [Control(role: "Button", label: "Send")], box = [Control(role: "TextArea", label: "Message")]
        @Sendable func outcome(_ step: String, _ controls: [Control], fromPerson: Bool) async -> String {
            let engine = Engine()                        // its questions are all answered no
            engine.fromPerson = fromPerson
            return await engine.perform(step, pid: -1, controls: controls).0.message
        }
        // A workflow's steps are the person's own saved words, and sending still asks.
        let workflow = Policy.$unconfirmedLink.withValue(true) { Task { await outcome("press Send", send, fromPerson: true) } }
        #expect(await workflow.value == "Cancelled. Nothing was pressed.")
        // The words in a link aren't the person's own, so typing them asks too.
        let link = Policy.$unconfirmedLink.withValue(true) { Task { await outcome("type hello", box, fromPerson: false) } }
        #expect(await link.value == "Cancelled. Nothing was typed.")
        // Outside such a run, "Never" goes ahead without asking, as before.
        #expect(await outcome("press Send", send, fromPerson: true) == "Send is gone.")
        #expect(await outcome("type hello", box, fromPerson: false) == "Message is gone.")
    }

    @Test func sendAndDeleteKeysAskFirst() {
        with(.risky) {
            // Every way of pressing Return asks, except in a search or address box.
            for k in ["return", "shift+return", "opt+return", "Option+Enter", "ctrl+m"] {
                #expect(Policy.mustAsk(keys: k), "\(k)")
                #expect(!Policy.mustAsk(keys: k, inSearchField: true), "\(k) in a search box")
            }
            // Delete moves the selection to the Trash in Mail and Finder, but only removes a character in a text box.
            for k in ["delete", "backspace", "forwarddelete", "fwddelete"] {
                #expect(Policy.mustAsk(keys: k), "\(k)")
                #expect(!Policy.mustAsk(keys: k, inTextField: true), "\(k) in a text box")
            }
            #expect(Policy.mustAsk(keys: "cmd+d"))                 // Don't Save
            #expect(Policy.mustAsk(keys: "opt+cmd+delete"))        // Delete Immediately
            #expect(!Policy.mustAsk(keys: "tab"))
            #expect(!Policy.mustAsk(keys: "down"))
        }
        with(.never) {
            #expect(!Policy.mustAsk(keys: "cmd+opt+delete"))
            #expect(!Policy.mustAsk(keys: "shift+return"))
            #expect(!Policy.mustAsk(keys: "delete"))
        }
    }

    @Test func neverLocksOrLogsOut() {
        #expect(Policy.forbidden(c("Lock Screen", "MenuItem")) != nil)
        #expect(Policy.forbidden(c("Apple > Log Out Alex…", "MenuItem")) != nil)
        #expect(Policy.forbidden(c("Force Quit…", "MenuItem")) != nil)
        #expect(Policy.forbidden(c("Apple > Abmelden …", "MenuItem")) != nil && Policy.forbidden(c("Apple > 退出登录“Alex”…", "MenuItem")) != nil)
        #expect(Policy.forbidden(c("Log In")) == nil)
        #expect(Policy.forbidden(c("Quit")) == nil)
        #expect(Policy.isForbidden(keys: "ctrl+cmd+q"))
        #expect(Policy.isForbidden(keys: "cmd+opt+esc"))
    }

    /// Space presses the selected button, whatever that is. Control-J and Control-O run the line in Terminal, as Return does.
    @Test func keysThatPressAskFirst() {
        with(.risky) {
            for k in ["space", "spacebar", "shift+space", "ctrl+space"] {
                #expect(Policy.mustAsk(keys: k), "\(k)")
                #expect(!Policy.mustAsk(keys: k, inTextField: true), "\(k) while typing")
            }
            for k in ["ctrl+j", "control+J", "ctrl+o", "opt+shift+return"] {
                #expect(Policy.mustAsk(keys: k) && Policy.mustAsk(keys: k, inTextField: true), "\(k)")
                #expect(!Policy.mustAsk(keys: k, inSearchField: true), "\(k) in a search box")
            }
            // With Command or Control held, Return sends from any box.
            for k in ["shift+cmd+return", "Shift+Command+Return", "cmd+opt+enter", "ctrl+shift+return", "ctrl+cmd+return", "ctrl+opt+shift+cmd+return", "cmd+return", "ctrl+return"] {
                #expect(Policy.mustAsk(keys: k) && Policy.mustAsk(keys: k, inSearchField: true, inTextField: true), "\(k)")
            }
            for k in ["cmd+j", "cmd+o", "j", "o", "opt+space"] { #expect(!Policy.mustAsk(keys: k), "\(k)") }
        }
        with(.never) { for k in ["space", "ctrl+j", "shift+cmd+return"] { #expect(!Policy.mustAsk(keys: k), "\(k)") } }
        #expect(Policy.returnKeys == ["return", "shift+return", "opt+return", "opt+shift+return", "ctrl+m", "ctrl+j", "ctrl+o"])
    }
    /// Space presses whatever has the keyboard. On the page itself or in a list that is nothing, so it doesn't ask there.
    @Test func spaceAsksOnlyWhereItCouldPressSomething() async {
        let was = Preferences.ask; defer { Preferences.ask = was }
        typealias F = Agent.Focus
        let free: [F] = [F(role: "AXWebArea"), F(role: "AXList"), F(role: "AXTable"), F(role: "AXOutline"), F(role: "AXGrid"), F(role: "AXBrowser"), F(role: "AXScrollArea"),
                         F(role: "AXGroup", subrole: "AXVideo"), F(role: "AXTextArea"), F(role: "AXTextField"), F(role: "AXComboBox")]
        // Something to press, something macOS has no better word for, a page that is still loading, or nothing at all.
        let asks: [F?] = ["AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuItem", "AXMenu", "AXRow", "AXCell", "AXGroup", "AXImage", "AXStaticText", "AXWindow", "AXSheet", "AXUnknown", ""].map { F(role: $0) }
            + [F(role: "AXWebArea", isRead: false), F(role: "AXWebArea", inMenu: true), F(role: "AXList", inMenu: true), nil]
        let engine = Engine(); engine.dryRun = true                       // it asks as always, and presses nothing
        nonisolated(unsafe) var asked = 0
        engine.confirm = { _ in asked += 1; return false }
        func asking(_ keys: String, _ f: F?) async -> Bool {
            asked = 0
            return await Agent.$pretend.withValue({ f }) { _ = await engine.perform("press \(keys)", pid: -1, controls: []); return asked == 1 }
        }
        Preferences.ask = .risky
        for f in free { for k in ["space", "shift+space", "ctrl+space"] { #expect(await !asking(k, f), "\(k) on \(f)") } }
        for f in asks { for k in ["space", "shift+space", "ctrl+space"] { #expect(await asking(k, f), "\(k) on \(String(describing: f))") } }
        // Only Space. Delete in a list moves something to the Trash, and Return may open or send it.
        for k in ["backspace", "return"] { for role in ["AXList", "AXWebArea"] { #expect(await asking(k, F(role: role)), "\(k) on \(role)") } }
        Preferences.ask = .everything; #expect(await asking("space", F(role: "AXWebArea")))
        Preferences.ask = .never; #expect(await !asking("space", F(role: "AXButton")))
        // Paying asks whatever the setting, also when a key presses the button.
        for level in [Policy.Ask.never, .sending, .risky] {
            Preferences.ask = level
            for name in ["Buy now", "Pay $12.00", "Jetzt kaufen", "Place order"] { for k in ["space", "return", "enter", "cmd+return"] { #expect(await asking(k, F(role: "AXButton", name: name)), "\(k) on \(name) at \(level)") } }
            #expect(await asking("return", F(role: "AXTextField", byReturn: "Pay")), "Return in a box presses the window's own button")
            #expect(await asking("return", F(role: "", byReturn: "Pay")), "also when nothing has the keyboard")
            #expect(await asking("return", F(role: "AXTextField", onPage: ["Back", "Pay now"])), "and in a form on a website")
            for role in ["AXCheckBox", "AXRadioButton", "AXIncrementor"] { #expect(await asking("return", F(role: role, onPage: ["Pay now"])), "also on \(role)") }
            #expect(await asking("return", F(role: "AXTextField", onPage: ["Submit payment"])))
            #expect(await asking("return", F(role: "AXWebArea", onPage: ["Pay now"], isRead: false)), "a frame that isn't there yet")
            #expect(await !asking("return", F(role: "AXWebArea", onPage: ["Pay now"])) || level != .never)
            for k in ["space", "return"] { #expect(await asking(k, F(role: "", onPage: ["Pay now"])), "\(k) where nobody says what has the keyboard") }
            #expect(await asking("return", F(role: "AXTextField", cutShort: true)), "a page it couldn't read to its end may have one")
            #expect(await !asking("space", F(role: "AXTextField", name: "Buy milk", byReturn: "Pay")))
            #expect(await !asking("space", F(role: "AXWebArea", name: "Buy now")))
        }
        Preferences.ask = .never
        for f in [F(role: "AXTextArea", onPage: ["Pay now"]), F(role: "AXTextField", onPage: ["Back", "Search"]), F(role: "AXWindow", name: "order.py — shop"), F(role: "AXSheet", name: "Transfer notes")] { #expect(await !asking("return", f), "\(f)") }
        #expect(await !asking("return", F(role: "AXTextField", name: "Buy milk")))
        #expect(await !asking("return", F(role: "AXButton", name: "Send")))
        #expect(await !asking("tab", F(role: "AXButton", name: "Buy now")))
    }
    /// A button that pays counts wherever it stands on the page. One that may only be about a newsletter doesn't.
    @Test func aStrongWordForPayingCountsBesideAWeakOne() {
        for n in ["Confirm payment and subscribe", "Submit payment and subscribe", "Subscribe and pay", "Upgrade and confirm payment", "Donate and confirm payment", "Abonnieren und bezahlen", "Jetzt abonnieren und kaufen",
                  "S’abonner et payer", "Suscribirse y pagar", "Place order", "Pay now", "Send money"] { #expect(Agent.paysAnywhere(n), "\(n)") }
        for n in ["Subscribe", "Upgrade", "Donate", "Start free trial", "Abonnieren", "Sign in", "Search", ""] { #expect(!Agent.paysAnywhere(n), "\(n)") }
    }
    /// The AI's keys go by the same rule, and a run of them ends where the next one could press something.
    @Test func aRunOfSpacesEndsAtAButton() async {
        let was = Preferences.ask; defer { Preferences.ask = was }
        Preferences.ask = .risky
        let a = Agent(Cloud(.init(provider: .onDevice, model: "")))
        nonisolated(unsafe) var asked = 0, sent = 0, buttonAfter = 99, role = "AXWebArea"
        a.confirm = { _ in asked += 1; return true }
        a.keys = { k, _ in sent += 1; return .worked("Pressed \(k)") }
        func press(_ keys: String, times: Int) async {
            asked = 0; sent = 0
            await Agent.$pretend.withValue({ .init(role: sent >= buttonAfter ? "AXButton" : role) }) { _ = await a.perform(.init(id: "1", name: "keys", input: ["keys": keys, "times": times]), pid: -1) }
        }
        await press("ctrl+space", times: 4); #expect(asked == 0 && sent == 4)
        buttonAfter = 2; await press("ctrl+space", times: 4); #expect(asked == 0 && sent == 2)
        buttonAfter = 0; await press("ctrl+space", times: 4); #expect(asked == 1 && sent == 4)          // the yes was for all four
        role = "AXTextArea"; buttonAfter = 2; await press("delete", times: 4); #expect(asked == 0 && sent == 2)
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
        for level in [Policy.Ask.risky, .everything] {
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
            #expect(!Policy.mustAsk(keys: "opt+cmd+q"))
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
        // "apple.com.au" is another site than "apple.com", whoever owns it. A dot that ends the sentence still ends the name.
        for goal in ["open apple.com.au", "Open apple.com.au.", "go to apple dot com dot au", "open https://www.apple.com.au/iphone", "“apple.com.au”", "apple.com.auを開いて", "open apple.com.中国", "open apple.com.evil.example"] {
            #expect(Policy.webNeedsOK(url("https://apple.com"), goal: goal), "\(goal)")
        }
        #expect(!Policy.webNeedsOK(url("https://apple.com.au"), goal: "Open apple.com.au.") && !Policy.webNeedsOK(url("https://www.apple.com.au"), goal: "go to apple dot com dot au"))
        for goal in ["Open apple.com.", "Open apple.com. Then press Buy", "open apple.com...", "open apple.com.\nThen scroll", "He said “open apple.com.”", "(see apple.com.)", "open apple.com.au and apple.com", "apple.com。", "打开apple.com。", "open apple.com, then apple.com.au"] {
            #expect(!Policy.webNeedsOK(url("https://apple.com"), goal: goal), "\(goal)")
        }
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
        #expect(Language.instant("undo") == .undo(that: false))
        #expect(Language.instant("Undo that.") == .undo(that: true))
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

    /// "Tell me when…" looks again and again, and the person may open a blocked site in between.
    @Test func nothingIsReadWhileItIsOffLimits() {
        var reads = 0
        func look(_ refused: [Bool]) -> String? { var r = refused; return Policy.words(refused: { r.removeFirst() }, read: { reads += 1; return "words" }) }
        #expect(look([false, false]) == "words" && reads == 1)
        #expect(look([true]) == nil && reads == 1)                      // off limits: not even read
        #expect(look([false, true]) == nil && reads == 2)               // it became so while being read: dropped
        // The real check, on an app that is always there.
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier else { return }
        let was = Preferences.blockedApps
        Preferences.blockedApps = was + ["com.apple.finder"]
        #expect(Policy.words(finder, limit: 10) == nil)
        Preferences.blockedApps = was
        #expect(Policy.words(finder, limit: 10) != nil)
    }

    /// Guide Mode answers its own questions with yes, so it must not reach what a yes would do: "forget everything" really forgot.
    /// Another AI, or a link nobody checked, gets what is on screen now with the person's OK. Not what was there last week, nor what they told LordMouse.
    @Test func whatIsKeptForThePersonStaysOutOfOtherAIs() async {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier else { return }
        let on = Recall.on, notes = Memory.notes
        defer { Recall.on = on; Memory.notes = notes }
        Recall.on = true
        let a = Agent(Cloud(.init(provider: .onDevice, model: ""))), e = Engine()
        nonisolated(unsafe) var searched = 0
        e.onRecall = { _ in searched += 1 }
        for mine in [true, false] {
            a.fromPerson = mine; e.fromPerson = mine; searched = 0
            #expect(a.tools().contains { $0.name == "recall" } == mine)
            #expect(await e.perform("search my screen memory for bank", pid: -1, controls: []).0.ok == mine && searched == (mine ? 1 : 0))
        }
        // It doesn't get there by calling a tool it wasn't offered either.
        let d = await a.perform(.init(id: "1", name: "recall", input: ["query": "bank"]), pid: -1)
        #expect(d.error && d.screen == nil && d.text.contains("only for the user"))
        // The Dock has no window, so nothing of the person's is read here. The person's own AI is told what to remember in an app. An agent that only looks at it isn't.
        Memory.notes = [.init(text: "Invoices go in Paid", app: "com.apple.dock", appName: "Dock")]
        func looks(_ a: Agent) async -> String { a.read = { _ in .init() }; return await a.look(dock).0 }
        #expect(await looks(Agent(Cloud(.init(provider: .onDevice, model: "")))).contains("Invoices go in Paid"))
        #expect(await !Agent.describe(dock).contains("Invoices go in Paid"))
    }
    /// Watching goes on for hours after the request, so another AI or an unchecked link can't start it by itself.
    @Test func onlyThePersonStartsAWatchWithoutAQuestion() async {
        let e = Engine()
        nonisolated(unsafe) var asked: [Engine.Question] = [], watching: [String] = []
        func says(_ yes: Bool) { e.confirm = { q in asked.append(q); return yes } }
        says(true)
        e.onWatch = { what, _ in watching.append(what) }
        func ask() async -> Bool { asked = []; watching = []; return await e.perform("tell me when the export finishes", pid: -1, controls: []).0.ok }
        #expect(await ask() && asked.isEmpty && watching == ["the export finishes"])
        e.fromPerson = false
        #expect(await ask() && asked.count == 1 && watching == ["the export finishes"])
        #expect(asked.first?.detail == "the export finishes")          // the agent's words, shown in full
        says(false); #expect(await !ask() && asked.count == 1 && watching.isEmpty)
        e.dryRun = true; says(true); #expect(await !ask() && watching.isEmpty)
    }
    /// What the model picks is pressed at once only when it stands for the words. While part of a long list wasn't read, another row is a guess.
    @Test func anotherRowThanTheOneNamedIsAGuess() async {
        let was = Preferences.ask; defer { Preferences.ask = was }
        Preferences.ask = .risky
        let e = Engine()
        nonisolated(unsafe) var asked = 0, pressed: [String] = [], pick = Control(role: "Button", label: "")
        e.problem = { nil }; e.choose = { _, _, counts in counts ? nil : pick }
        e.confirm = { _ in asked += 1; return false }
        e.hands = { c, _, _ in pressed.append(c.label); return .worked("Pressed") }
        /// Whether it asked before pressing `label`.
        func asks(_ step: String, _ label: String, _ role: String, others: [Control] = [], unread: Int = 500) async -> Bool {
            asked = 0; pressed = []; pick = Control(role: role, label: label)
            _ = await e.perform(step, pid: -1, controls: others + [pick], left: .init(rows: unread, of: 900))
            #expect(asked + pressed.count == 1, "\(step): \(label)")
            return asked == 1
        }
        #expect(await asks("Zurich invoice", "Geneva invoice", "Row"))
        #expect(await asks("Zurich invoice", "Archive", "Button"))
        for how in ["double-click", "right-click"] { #expect(await asks("\(how) Zurich invoice", "Geneva invoice", "Row"), "\(how)") }
        #expect(await !asks("double-click Zurich invoice", "Zurich invoice", "Row"))
        #expect(await !asks("double-click Zurich invoice", "Invoice 12, Zurich AG", "Row", unread: 0))
        #expect(await !asks("new email", "New Message", "Button"))
        #expect(await !asks("Zurich invoice", "Zurich invoice", "Row"))
        #expect(await !asks("Zurich invoice", "Invoice 12, Zurich AG", "Row", unread: 0))       // all of the list was read
        // Only a count has the word that was asked for, so anything unrelated is a guess, with the whole list read too.
        let inbox = [Control(role: "Row", label: "Inbox", frame: CGRect(x: 0, y: 0, width: 200, height: 20)), Control(role: "Button", label: "263 unread", frame: CGRect(x: 160, y: 0, width: 30, height: 20))]
        #expect(await asks("show unread messages", "Archive", "Button", others: inbox, unread: 0))
        #expect(await !asks("show unread messages", "Unread only", "CheckBox", others: inbox, unread: 0))
    }
    @Test func guideModeNeitherForgetsNorRemembers() async {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier else { return }
        let notes = Memory.notes, instructions = Memory.instructions
        defer { Memory.notes = notes; Memory.instructions = instructions }
        Memory.reset(); Memory.remember("My team is called Design"); Memory.instructions = "British English"
        let e = Engine()
        e.dryRun = true; e.confirm = { _ in true }
        for q in ["forget everything you remember", "vergiss alles", "remember that I like tea"] {
            let o = await e.perform(q, pid: finder, controls: []).0
            #expect(Memory.notes.map(\.text) == ["My team is called Design"] && Memory.instructions == "British English", "\(q)")
            #expect(o.message.contains("Guide Mode changes nothing"), "\(q): \(o.message)")
        }
        // Outside Guide Mode it does as it is told, and forgets only with a yes.
        e.dryRun = false; e.confirm = { _ in false }
        _ = await e.perform("remember that I like tea", pid: finder, controls: [])
        #expect(Memory.notes.count == 2)
        _ = await e.perform("forget everything you remember", pid: finder, controls: [])
        #expect(Memory.notes.count == 2)
        e.confirm = { _ in true }
        _ = await e.perform("forget everything you remember", pid: finder, controls: [])
        #expect(Memory.notes.isEmpty && Memory.instructions.isEmpty)
    }
    /// "Open Finder, then what's in it?" from an agent: the app it lands in may be off limits, and its words stay there.
    @Test func aQuestionAboutABlockedAppIsRefused() async {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier else { return }
        let was = Preferences.blockedApps
        defer { Preferences.blockedApps = was }
        Preferences.blockedApps = was + ["com.apple.finder"]
        let no = Policy.refusal(finder)?.words
        #expect(no != nil)
        // Without an AI too, so it's clear that the check comes before anything else.
        for reason in [nil, Brain.NotReady.turnedOff] {
            await Brain.$pretend.withValue(reason) {
                for q in ["what is in this window?", "how many files are there", "was steht in diesem Fenster?", "このウィンドウには何がありますか？"] {
                    let o = await Engine().perform(q, pid: finder, controls: []).0
                    #expect(o.message == no, "\(q)")
                }
            }
        }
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
        #expect(Spend.price(.claude, "claude-opus-5-6") == Spend.Price(input: 4, output: 20, cacheRead: 0.20))
        #expect(Spend.price(.claude, "claude-opus-5-5") == Spend.Price(input: 4, output: 20, cacheRead: 0.20))
        #expect(Spend.price(.claude, "claude-sonnet-5-6") == Spend.Price(input: 2, output: 10, cacheRead: 0.10))
        #expect(Spend.price(.claude, "claude-fable-5-1")?.cacheRead == 0.25)
        #expect(Spend.price(.claude, Cloud.Provider.claude.defaultModel) != nil)      // the model LordMouse picks always has a price
        #expect(Spend.price(.claude, "claude-opus-5") == Spend.Price(input: 5, output: 25, cacheRead: 0.5))
        #expect(Spend.price(.openRouter, "anthropic/claude-sonnet-5-5")?.input == 2)
        #expect(Spend.price(.ollama, "llama4")?.input == 0)
        #expect(Spend.price(.openAI, "some-model") == nil)
        let cost = Spend.dollars(.init(input: 1_000_000, output: 100_000, cacheRead: 2_000_000, cacheWrite: 0), Spend.Price(input: 4, output: 20, cacheRead: 0.2))
        #expect(abs(cost - 6.4) < 0.0001)
    }

    /// Haiku 5.5 costs five times more when the prompt is over 100,000 tokens, those from the cache included.
    @Test func longPromptsCostMore() {
        let keys = [Spend.key(), "spend.prices"], was = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (k, v) in zip(keys, was) { UserDefaults.standard.set(v, forKey: k) } }
        for k in keys { UserDefaults.standard.removeObject(forKey: k) }
        func cost(_ t: Cloud.Tokens, _ p: Cloud.Provider = .claude, _ m: String = "claude-haiku-5-5") -> Double { Spend.record(.init(provider: p, model: m), t) ?? -1 }
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.0000001 }
        #expect(near(cost(.init(input: 100_000, output: 1_000)), 0.0105))                                  // up to 100,000
        #expect(near(cost(.init(input: 100_001, output: 1_000)), 0.0525005))                               // over: all of it, and the answer
        #expect(near(cost(.init(input: 10_000, output: 1_000, cacheRead: 80_000, cacheWrite: 20_000)), 0.005 + 0.0025 + 0.004 + 0.0125))
        #expect(near(cost(.init(input: 10_000, output: 1_000)), 0.0015))                                   // each request on its own
        #expect(near(cost(.init(input: 100_001), .openRouter, "anthropic/claude-haiku-5-5"), 0.0500005))
        #expect(near(Spend.month().dollars, 0.0105 + 0.0525005 + 0.024 + 0.0015 + 0.0500005))              // what the monthly limit goes by
        #expect(near(cost(.init(input: 500_000), .claude, "claude-sonnet-5-6"), 1))                        // the others cost the same at any length
        Spend.setPrice(.init(input: 1, output: 1), .claude, "claude-haiku-5-5")
        #expect(near(cost(.init(input: 200_000)), 0.2))                                                    // a price the person entered stays theirs
    }
}
