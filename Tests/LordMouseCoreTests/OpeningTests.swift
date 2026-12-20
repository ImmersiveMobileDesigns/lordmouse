import Foundation
import Testing
@testable import LordMouseCore

/// Pages of Settings, new tabs, and websites a task has been on.
@Suite(.asksAsUsual) struct Opening {
    let apps = ["google chrome": URL(fileURLWithPath: "/A/Google Chrome.app"), "system settings": URL(fileURLWithPath: "/A/S.app"), "time machine": URL(fileURLWithPath: "/A/Time Machine.app")]
    func name(_ s: String) -> String? { if case .pane(let n, _)? = Finder_.resolve(s, apps: apps) { n } else { nil } }

    @Test func settingsPagesGoByTheirNames() {
        for (said, page) in [("night light settings", "Display settings"), ("the power settings", "Battery settings"), ("mac date and time settings", "Date & Time settings"), ("wi-fi settings", "Wi-Fi settings"), ("Bluetooth", "Bluetooth settings"),
                             ("bluetooth settings", "Bluetooth settings"), ("Privacy & Security settings", "Privacy & Security settings"), ("my trackpad preferences", "Trackpad settings"), ("system language settings", "Language & Region settings"), ("software update", "Software Update")] {
            #expect(name(said) == page, "\(said)")
        }
        // An app or a website has these too: the AI looks which are meant.
        for said in ["account settings", "my account settings", "language settings", "camera settings", "microphone settings", "theme settings", "password settings", "general settings", "sound", "time machine", "settings", "system settings"] { #expect(name(said) == nil, "\(said)") }
        #expect(Finder_.resolve("system settings", apps: apps) == .app(apps["system settings"]!) && Finder_.resolve("time machine", apps: apps) == .app(apps["time machine"]!))
        #expect(Language.instant("open bluetooth settings") == .open("bluetooth settings"))
        // Every page is one macOS has, here at least, and no name leads to two.
        for p in Finder_.panes { #expect(Finder_.has(p.id), "\(p.id)") }
        let all = Finder_.panes.flatMap(\.said)
        #expect(Set(all).count == all.count)
    }

    @Test func itsOwnSettingsHaveTheirPages() {
        for (said, page) in [("LordMouse Settings", 0), ("lord mouse settings", 0), ("the AI settings in LordMouse", 1), ("LordMouse safety settings", 2), ("LordMouse privacy settings", 7), ("voice settings in LordMouse", 0)] {
            #expect(Finder_.resolve(said, apps: apps) == .own(page), "\(said)")
        }
        for said in ["LordMouse", "lordmouse notes settings", "LordMouse.app", "settings"] { #expect(Finder_.ownSettings(said) == nil, "\(said)") }
        #expect(Policy.refusal(.own(0)) == nil)
    }

    @Test func aNewTabIsAskedForInManyWays() {
        for s in ["youtube in a new tab", "YouTube in another tab", "youtube in a new browser tab", "YouTube in einem neuen Tab", "YouTube in einem neuen", "YouTube en una pestaña nueva", "YouTube dans un nouvel onglet", "YouTube in una nuova scheda",
                  "YouTube in een nieuw tabblad", "YouTube em uma nova aba", "YouTube numa nova guia", "नए टैब में YouTube", "新しいタブでYouTube", "새 탭에서 YouTube", "在新标签页中YouTube"] {
            #expect(Finder_.asksAnew(s)?.lowercased() == "youtube", "\(s)")
            #expect(Finder_.resolve(s, apps: apps) == .web(URL(string: "https://www.youtube.com")!), "\(s)")
        }
        for s in ["youtube", "new tab", "a new tab", "new york times", "youtube in a tab", "in a new tab", "window", "youtube in a new window", "YouTube dans une nouvelle fenêtre"] { #expect(Finder_.asksAnew(s) == nil, "\(s)") }
        // Going to another tab is going to the one that is there.
        #expect(!Finder_.wantsNew("switch to gmail in another tab", "gmail in another tab") && Finder_.wantsNew("open gmail in another tab", "gmail in another tab"))
        // For an app it takes more than starting it again.
        #expect(Finder_.resolve("chrome in a new tab", apps: apps) == nil)
    }

    @Test func aWebsiteTheTaskWasOnIsNotAskedAboutAgain() async {
        let p = Pretend { n in
            switch n {
            case 0: Pretend.reply(("open", ["name": "https://maps.example.com/oslo"]))
            case 1: Pretend.reply(("open", ["name": "maps.example.com", "new_tab": true]))
            case 2: Pretend.reply(("open", ["name": "https://maps.example.com/?note=secret"]))
            case 3: Pretend.reply(("open", ["name": "secret.example.com"]))
            default: Pretend.reply(Pretend.finish("Found it."))
            }
        }
        let opened = Opened()
        p.agent.opens = { t, anew in opened.all.append((t.name, anew)); return (.worked("Opened \(t.name)"), nil) }
        _ = await p.run("find a map of Oslo")
        // The first is a name nobody said. Back there is fine; with words in its address, or to a neighbour of it, isn't.
        #expect(p.questions == ["Open maps.example.com", "Open maps.example.com", "Open secret.example.com"])
        #expect(opened.all.map(\.1) == [false, true, false, false])
    }
    final class Opened: @unchecked Sendable { var all: [(String, Bool)] = [] }

    @Test func itsOwnSettingsAreThePersons() async {
        let p = Pretend { n in n == 0 ? Pretend.reply(("open", ["name": "LordMouse settings"])) : Pretend.reply(Pretend.finish("There you can change it.")) }
        p.agent.opens = { _, _ in (.worked("Opened LordMouse Settings"), nil) }
        _ = await p.run("where do I change how you talk?")
        #expect(p.told(1).contains("isn't yours to use"))
        // Nobody else's: not to open, and not to press anything in when they are open already.
        for run in [Run(agent: 1), Run(phone: "a"), Run(scheduled: true), Run(unchecked: true)] {
            await Run.$current.withValue(run) { #expect(Policy.refusal(.own(0)) != nil && Policy.refusal(getpid()) != nil); #expect(await !Finder_.open(.own(0)).0.ok) }
        }
        // The person can open them. What an AI does for them there is refused all the same.
        #expect(Policy.refusal(.own(0)) == nil && Policy.refusal(getpid()) != nil)
    }
}
