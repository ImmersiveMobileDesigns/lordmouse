import Testing
import Foundation
@testable import LordMouseCore

/// Fixtures/quick-phrases.txt: "what is said => what it does", or "-" when it isn't a plain command.
private let phrases: [(said: String, means: String)] = {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/quick-phrases.txt")
    let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    return text.split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("#") }.compactMap { line in
        let parts = line.components(separatedBy: " => ")
        return parts.count == 2 ? (parts[0], parts[1]) : nil
    }
}()
private func meant(_ said: String) -> Quick? { Quick.find(said) ?? Quick.named(said) }

/// An action the way the table writes it.
private func written(_ q: Quick?) -> String {
    guard let q else { return "-" }
    func place(_ p: Quick.Place) -> String {
        switch p {
        case .left: "left"
        case .right: "right"
        case .top: "top"
        case .bottom: "bottom"
        case .middle: "middle"
        case .topLeft: "top-left"
        case .topRight: "top-right"
        case .bottomLeft: "bottom-left"
        case .bottomRight: "bottom-right"
        case .otherScreen: "other-screen"
        }
    }
    func far(_ f: Quick.Far) -> String {
        switch f {
        case .little: "little"
        case .usual: "usual"
        case .lot: "lot"
        case .turns(let n): "turns \(n)"
        case .screens(let n): "screens \(n)"
        }
    }
    func tab(_ t: Quick.Tab) -> String {
        switch t {
        case .next: "next"
        case .previous: "previous"
        case .at(let n): "\(n)"
        case .last: "last"
        case .recent: "recent"
        case .new: "new"
        case .close: "close"
        case .reopen: "reopen"
        }
    }
    func done(_ d: Quick.Do) -> String {
        switch d {
        case .minimize: "minimize"
        case .maximize: "maximize"
        case .restore: "restore"
        case .close: "close"
        case .quit: "quit"
        case .move(let p): place(p)
        }
    }
    let s: String
    switch q.act {
    case .scroll(let w, let f): s = "scroll \(w.rawValue) \(far(f))"
    case .edge(let top): s = top ? "scroll top" : "scroll bottom"
    case .glide(let w, let speed): s = "glide \(w?.rawValue ?? "same") \(speed?.rawValue ?? "usual")"
    case .halt: s = "halt"
    case .tab(let t): s = "tab \(tab(t))"
    case .volume(let n): s = "volume \(n < 0 ? "" : "+")\(n)"
    case .level(let n): s = "volume \(n)"
    case .sound(let on): s = "sound \(on == nil ? "toggle" : on == true ? "on" : "off")"
    case .window(let d, let name): s = "window \(done(d))" + (name.map { " of \($0)" } ?? "")
    case .front(let name): s = "front \(name)"
    case .back, .backWindow: s = "back"
    case .click(let b, let n): s = "click \(b.rawValue) \(n)"
    case .point(let w, let n): s = "point \(w.rawValue) \(n)"
    case .pointAt(let p): s = "point \(place(p))"
    case .drag(let w, let n): s = "drag \(w.rawValue) \(n)"
    case .hold(let keys, let n): s = "hold \(keys.joined(separator: "+"))" + (n.map { " for \($0)" } ?? "")
    case .release: s = "release"
    case .which(let u): s = "which \(u.rawValue)"
    }
    return q.times > 1 ? "\(s) x\(q.times)" : s
}

@Test func plainCommandsMeanWhatTheTableSays() {
    #expect(phrases.count > 200)
    for (said, means) in phrases {
        let got = written(meant(said))
        #expect(got == means, "\(said)")
    }
}

@Test func politenessAndPunctuationChangeNothingInAPlainCommand() {
    for (said, means) in phrases where means != "-" {
        // A name keeps the letters it was said with.
        for more in ["Please \(said).", "\(said) please", "Can you \(said)?", "  \(said.uppercased())  "] {
            let got = written(meant(more)).lowercased()
            #expect(got == means.lowercased(), "\(more)")
        }
    }
}

@Test func anAnswerCompletesWhatWasLeftOut() {
    func a(_ u: Quick.Unsure, _ said: String) -> Quick.Act? { Quick.answer(u, said)?.act }
    #expect(a(.window, "left") == .window(.move(.left), nil))
    #expect(a(.window, "To the other screen.") == .window(.move(.otherScreen), nil))
    #expect(a(.volume, "forty percent") == .level(40))
    #expect(a(.volume, "Up.") == .volume(10))
    #expect(a(.volume, "mute") == .sound(false))
    #expect(a(.pointer, "to the center") == .pointAt(.middle))
    #expect(a(.pointer, "left") == .point(.left, 120))
    #expect(a(.drag, "right 200 pixels") == .drag(.right, 200))
    for u in Quick.Unsure.allCases { for said in ["", "open Notes", "what is this", "never mind"] { #expect(a(u, said) == nil, "\(u): \(said)") } }
    // Only right after the question. On its own "left" is nothing.
    #expect(Quick.order("left") == nil && Quick.order("left", asked: .window)?.act == .window(.move(.left), nil))
    // Another command instead of an answer is that command.
    #expect(Quick.order("next tab", asked: .volume)?.act == .tab(.next))
}

/// What `order` knows is done by fixed rules and never gets to an AI. The rest does, as it always did.
@Test func plainCommandsNeedNoAI() {
    for said in ["Scroll down a bit.", "next tab", "switch to tab 3", "volume to 40", "mute", "minimize", "switch to Chrome", "click", "hold shift", "move the window", "नीचे स्क्रॉल करो"] {
        #expect(Quick.order(said) != nil, "\(said)")
    }
    for said in ["scroll down and tell me the price", "next tab and close it", "scroll to the reviews", "close the tab with the invoice", "open Notes", "click Save", "click the blue button",
                 "minimize everything", "switch to the tab with my mail", "turn the volume of the video down", "press cmd+t", "type hello", "what does this page say?", "mute the microphone", ""] {
        #expect(Quick.order(said) == nil, "\(said)")
    }
    #expect(Quick.find(String(repeating: "scroll down ", count: 500)) == nil && Quick.order(String(repeating: "scroll down ", count: 500)) == nil)
    for said in ["Restore", "release", "Minimize.", "maximize", "mute"] { #expect(Quick.mayBeAButton(said)) }
    for said in ["restore the window", "minimize Chrome", "next tab"] { #expect(!Quick.mayBeAButton(said)) }
}

/// "The second tab" answers "which tab has the invoice?", and goes to the AI that asked.
@Test func whatAnAIAskedIsAnsweredToIt() {
    for said in ["second tab", "the second tab", "next tab", "switch to Work", "switch to tab 3", "left click", "move the window", "to the top", "to the bottom", "volume up", "volume to 40", "a bit louder"] {
        #expect(Quick.order(said) != nil && Quick.order(said, after: .question) == nil, "\(said)")
    }
    // What was always a plain command is never an answer.
    #expect(Quick.order("scroll down", after: .question)?.act == .scroll(.down, .usual))
    // It got stuck without asking: only a name may be about that.
    #expect(Quick.order("next tab", after: .unfinished)?.act == .tab(.next) && Quick.order("switch to Work", after: .unfinished) == nil)
    // LordMouse's own question comes before that.
    #expect(Quick.order("left", asked: .window, after: .question)?.act == .window(.move(.left), nil))
}

/// Held down, Control+W would close one tab after the other.
@Test func controlIsNotHeldWithAKeyThatTypes() {
    for said in ["hold control w", "hold ctrl and c", "hold option w", "hold up", "hold down"] { #expect(Quick.order(said) == nil, "\(said)") }
    for said in ["hold shift", "hold control", "hold the up key", "hold w"] {
        guard case .hold? = Quick.order(said)?.act else { Issue.record("\(said)"); continue }
    }
}

/// Once its window is closed, a step must say itself where it goes, or be about no window.
@Test func afterClosingAWindowNothingLandsInAnother() {
    #expect(Quick.order("close the window")?.act == .window(.close, nil))
    // More than one step is never a plain command.
    #expect(Quick.order("close the window and type hello") == nil && Quick.order("close this tab and then press enter") == nil)
    for said in ["open Notes", "switch to Chrome", "maximize Chrome"] { #expect(Quick.leadsToAWindow(said), "\(said)") }
    for said in ["type hello", "press enter", "scroll down", "close the window", "click Save", ""] { #expect(!Quick.leadsToAWindow(said) && !Quick.needsNoWindow(said), "\(said)") }
    for said in ["mute", "volume to 40", "stop scrolling", "minimize Chrome"] { #expect(Quick.needsNoWindow(said), "\(said)") }
}

/// "Close this window and scroll down" goes step by step, so nothing lands in the window that was behind it.
@Test func aRequestThatClosesAWindowOnTheWay() {
    #expect(Quick.closing("close this window and scroll down") == ["close this window", "scroll down"])
    #expect(Quick.closing("scroll down, then close the window, then open Notes")?.count == 3)
    // Nothing comes after it, an AI is needed before it, or no window closes.
    for said in ["close this window", "scroll down and close the window", "write a poem about it and then close the window and then scroll down", "scroll down and then next tab", ""] {
        #expect(Quick.closing(said) == nil, "\(said)")
    }
}

@Test func aBrowserTabIsOnlyForABrowser() {
    let new = Quick(.tab(.new))
    #expect(Quick.order("new browser tab") == new)
    #expect(Quick.wantsABrowser("new browser tab", new, in: "com.apple.finder") && !Quick.wantsABrowser("new browser tab", new, in: "com.apple.Safari"))
    #expect(!Quick.wantsABrowser("new tab", new, in: "com.apple.finder"))
}

@Test func tabKeysAreOnlyThoseAnAppIsKnownToHave() {
    #expect(Quick.keys(for: .next, in: "com.google.Chrome") == "cmd+shift+]" && Quick.keys(for: .previous, in: "com.apple.Safari") == "cmd+shift+[")
    #expect(Quick.keys(for: .at(3), in: "com.apple.Safari") == "cmd+3" && Quick.keys(for: .at(9), in: "com.google.Chrome") == nil)
    #expect(Quick.keys(for: .last, in: "org.mozilla.firefox") == "cmd+9" && Quick.keys(for: .last, in: "com.apple.Safari") == nil)
    #expect(Quick.keys(for: .at(9), in: "com.microsoft.VSCode") == "ctrl+9" && Quick.keys(for: .next, in: "com.apple.Terminal") == "ctrl+tab")
    for t in [Quick.Tab.next, .previous, .at(1), .last, .recent, .new, .close, .reopen] { #expect(Quick.keys(for: t, in: "com.example.unknown") == nil) }
    // Numbers mean something else in these, so their tabs are picked from the strip. In editors the one before is a key.
    #expect(Quick.keys(for: .next, in: "company.thebrowser.Browser") == "cmd+shift+]" && Quick.keys(for: .at(2), in: "company.thebrowser.Browser") == nil && Quick.keys(for: .last, in: "com.operasoftware.Opera") == nil)
    #expect(Quick.keys(for: .at(2), in: "com.vivaldi.Vivaldi") == "cmd+2" && Quick.keys(for: .recent, in: "com.microsoft.VSCode") == "ctrl+tab" && Quick.keys(for: .recent, in: "com.google.Chrome") == nil)
    #expect(Quick.isBrowser("com.apple.Safari") && Quick.isBrowser("company.thebrowser.Browser") && !Quick.isBrowser("com.microsoft.VSCode"))
    for app in ["com.google.Chrome", "com.apple.Safari", "com.microsoft.VSCode", "com.apple.finder", "com.apple.Terminal", "company.thebrowser.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi", "com.todesktop.230313mzl4w4u92", "com.googlecode.iterm2"] {
        // Closing a tab asks whatever the setting, and every one of these can be pressed.
        #expect(Quick.keys(for: .close, in: app).map { Policy.closingKeys.contains($0) } == true)
        for t in [Quick.Tab.next, .previous, .at(1), .last, .recent, .new, .close, .reopen] {
            guard let keys = Quick.keys(for: t, in: app) else { continue }
            let combo = KeyCombo.canonical(keys) ?? "", last = combo.components(separatedBy: "+").last ?? ""
            #expect(Hands.codes[last] != nil && !Policy.isForbidden(keys: keys), "\(app) \(keys)")
            #expect(Policy.riskyKeys.contains(combo) == (t == .close), "\(app) \(keys)")
        }
    }
}

@Test func anOpenAppIsFoundByItsName() {
    let open = [["Google Chrome"], ["Code", "Visual Studio Code"], ["Microsoft Word"], ["Notes"], ["QuickTime Player"], ["Finder"]]
    #expect(Quick.app(called: "Chrome", among: open) == 0 && Quick.app(called: "google chrome", among: open) == 0)
    #expect(Quick.app(called: "VS Code", among: open) == 1 && Quick.app(called: "Word", among: open) == 2 && Quick.app(called: "notes", among: open) == 3)
    // Too vague, not open, or no app at all.
    for said in ["player", "Safari", "deleted file from yesterday", ""] { #expect(Quick.app(called: said, among: open) == nil, "\(said)") }
    // Nobody can tell which of the two.
    #expect(Quick.app(called: "Mail", among: [["Proton Mail"], ["Canary Mail"]]) == nil)
    #expect(Quick.app(called: "Mail", among: [["Proton Mail"], ["Mail"]]) == 1)
}

@Test func aWindowGoesWhereItWasSent() {
    let one = CGRect(x: 0, y: 25, width: 1440, height: 800), two = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
    let w = CGRect(x: 100, y: 125, width: 600, height: 400)
    #expect(Quick.frame(.left, of: w, on: [one, two]) == CGRect(x: 0, y: 25, width: 720, height: 800))
    #expect(Quick.frame(.bottomRight, of: w, on: [one, two]) == CGRect(x: 720, y: 425, width: 720, height: 400))
    #expect(Quick.frame(.middle, of: w, on: [one, two]) == CGRect(x: 420, y: 225, width: 600, height: 400))
    // One that can't change its size keeps it, at the edge.
    #expect(Quick.frame(.right, of: w, on: [one, two], sizes: false)?.maxX == 1440)
    #expect(Quick.frame(.otherScreen, of: w, on: [one]) == nil)
    let there = Quick.frame(.otherScreen, of: w, on: [one, two])
    #expect(there.map { two.contains($0) } == true && there?.size == w.size)
}

@Test func howFarItScrolls() {
    #expect(Quick.points(.usual, shown: 1000) == 850 && Quick.points(.screens(200), shown: 1000) == 1700)
    #expect(Quick.points(.little, shown: 1000) < Quick.points(.usual, shown: 1000) && Quick.points(.usual, shown: 1000) < Quick.points(.lot, shown: 1000))
}
