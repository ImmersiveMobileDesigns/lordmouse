import AppKit
import Testing
@testable import LordMouseCore

@Test func onlyWhatNamesTheMacIsAboutTheMac() {
    let yes: [(String, Power.Act)] = [("lock my Mac", .lock), ("Lock the screen.", .lock), ("lock screen", .lock), ("please lock the computer", .lock), ("put my computer to sleep", .sleep), ("put the laptop in sleep mode", .sleep),
        ("log out of macOS", .logOut), ("sign me out of my Mac", .logOut), ("logout from this computer", .logOut), ("log off the Mac", .logOut), ("Can you log out of my Mac?", .logOut),
        ("shut down", .shutDown), ("shutdown my mac", .shutDown), ("turn my computer off", .shutDown), ("switch off the laptop please", .shutDown), ("shut the computer down", .shutDown),
        ("restart my Mac", .restart), ("reboot", .restart), ("reboot the computer", .restart)]
    for (said, act) in yes { #expect(Power.asked(said) == act && Language.instant(said) == .power(act), "\(said)") }
    // The account in the app in front, a game, a program, a lamp, or no request at all.
    for said in ["log out", "logout", "logout my account", "sign out", "log me out", "sign out of Gmail", "log out of the shop", "lock", "lock the door", "lock cells", "restart", "restart the game", "restart Chrome",
                 "don't shut down my Mac", "never restart the computer", "how do I restart my Mac", "what happens when I lock my Mac", "turn off the light", "turn off the screen", "shut down the server", "sleep", "go to sleep", "sleep timer",
                 "restart the machine", "shut down the system", "open the Mac settings", "restart my Mac later", "why did my computer shut down"] { #expect(Power.asked(said) == nil, "\(said)") }
}

@Test func endingTheAppsAlwaysAsks() async {
    for a in [Power.Act.logOut, .shutDown, .restart] { #expect(Power.mustAsk(a, plainly: true) && Power.question(a).risky && Power.question(a).detail != nil) }
    for a in [Power.Act.lock, .sleep] { #expect(Power.mustAsk(a, plainly: false)) }
    // A test never touches the Mac it runs on.
    #expect(Power.really == nil)
}

@Test func aNoMeansNothingHappensAndAStopAfterTheYesStillCounts() async {
    let e = Engine()
    let asked = Box(0)
    e.confirm = { q in asked.v += 1; return false }
    let (o, _, _) = await e.perform("restart my Mac", pid: -1, controls: [])
    #expect(asked.v == 1 && o.english == "Cancelled.")
    let t = Task { await Power.act(.restart) }
    t.cancel()
    #expect(await t.value == .stopped)
    // Guide Mode only says where it is.
    e.dryRun = true
    #expect(await e.perform("shut down", pid: -1, controls: []).0.english.contains("Apple menu") && asked.v == 1)
}
private final class Box: @unchecked Sendable { var v: Int; init(_ v: Int) { self.v = v } }

@Test func questionsAboutTheAppsHereAreToldFromOthers() {
    for s in ["what apps do I have?", "Which apps are installed", "which programs do i have installed on this mac?", "list my apps", "Show me all the installed apps.", "show me the list of apps on my computer", "which programs are on this computer",
              "what software is installed", "can you list all my installed programs please", "which apps i have", "which apps can you open", "show me the apps I have"] { #expect(Apps.asks(s) == .all, "\(s)") }
    for (s, n) in [("is Figma installed?", "Figma"), ("Is the ChatVia app installed on this Mac?", "ChatVia"), ("do I have Photoshop installed", "Photoshop"), ("do I have the Mail app?", "Mail"), ("do I have the Mail app on my Mac", "Mail"),
                   ("check if Node.js is installed", "Node.js"), ("tell me whether Slack is installed", "Slack"), ("is there an app called Beta Drop?", "Beta Drop"), ("is the Slack app on my computer", "Slack"),
                   ("have I got VS Code installed on this mac", "VS Code"), ("is Zoom already installed", "Zoom")] { #expect(Apps.asks(s) == .one(n), "\(s)") }
    for s in ["install Figma", "show me apps", "do I have mail?", "do I have a meeting today", "what does this app do?", "which app is this?", "open the apps page", "is it installed?", "the update is installed", "uninstall Skype", "list the files",
              "what's installed in the kitchen", "", "is a printer available?", "is Sam available", "is my report on this Mac", "is there an app on this Mac", "which programs are there", "what programs do I have", "list the programs",
              "is any antivirus installed", "do I have an antivirus installed", "is there enough space on this Mac"] { #expect(Apps.asks(s) == nil, "\(s)") }
}

@Test func anAppIsFoundByItsNameAndTheClosestIsOffered() {
    func u(_ s: String) -> URL { URL(fileURLWithPath: s) }
    let i = Apps.Index(names: ["figma": u("/Applications/Figma.app"), "github desktop": u("/Applications/GitHub Desktop.app"), "visual studio code": u("/Applications/Visual Studio Code.app"),
                               "activity monitor": u("/System/Applications/Utilities/Activity Monitor.app"), "finder": u("/System/Library/CoreServices/Finder.app"), "dock": u("/System/Library/CoreServices/Dock.app")])
    #expect(i.apps.map(\.name) == ["Activity Monitor", "Figma", "Finder", "GitHub Desktop", "Visual Studio Code"])
    #expect(i.named("figma")?.name == "Figma" && i.named("VS Code")?.name == "Visual Studio Code" && i.named("Photoshop") == nil && i.named("youtube") == nil)
    #expect(i.closest("Fijma")?.name == "Figma" && i.closest("GitHub")?.name == "GitHub Desktop" && i.closest("Photoshop") == nil)
    #expect(Apps.answer(.one("Figma"), agent: false, in: i).english == "Figma is installed on this Mac.")
    #expect(Apps.answer(.one("Fijma"), agent: false, in: i).english.contains("Do you mean Figma?"))
    let all = Apps.answer(.all, agent: false, in: i)
    #expect(all.english.hasPrefix("There are 4 apps on this Mac:\nFigma, Finder") && Apps.short(all).english == "There are 4 apps on this Mac")
    #expect(i.forAI().contains("utilities: Activity Monitor") && Apps.short(.worked("Done.")) == .worked("Done."))
}

/// The app that is really here, with its version.
@Test func theAppsOnThisMacAreKnown() {
    let i = Apps.now()
    #expect(i.named("Calculator") != nil && Apps.sure("is Calculator installed?") && !Apps.sure("is Qzzxv installed?"))
    #expect(Apps.answer(.one("Calculator"), agent: false).english.contains("Its version is"))
}

@Test func aShakyHandIsToldFromAMove() {
    // A tremor of 12 points, five times a second, with a stray click in it.
    let h = Hand(); var used = false, t = 0.0
    while t < 3 { used = h.uses(t, CGPoint(x: 500 + 12 * sin(t * 31), y: 400), .move) || used; t += 0.01 }
    #expect(!used && !h.uses(t, CGPoint(x: 500, y: 400), .press) && !h.uses(t + 0.1, CGPoint(x: 501, y: 400), .release))
    // Going somewhere, then a click there.
    h.now = Steady(); t = 0
    while t < 0.6 { _ = h.uses(t, CGPoint(x: 100, y: 100), .move); t += 0.02 }
    for i in 1...20 { _ = h.uses(t, CGPoint(x: 100 + 20 * Double(i), y: 100), .move); t += 0.02 }
    t += 0.8
    #expect(h.uses(t, CGPoint(x: 500, y: 100), .press))
    // One nudge of the wheel, and steady scrolling.
    h.now = Steady()
    #expect(!h.uses(1, .zero, .wheel(10)) && !h.uses(1.1, .zero, .wheel(-10)))
    for i in 0..<6 { used = h.uses(3 + Double(i) / 20, .zero, .wheel(30)) }
    #expect(used)
    // LordMouse moved the pointer itself.
    h.now = Steady(); _ = h.uses(0, .zero, .move); h.now.ours(0.5)
    #expect(!h.uses(0.6, CGPoint(x: 900, y: 0), .press))
}

/// `#expect` can't call what changes a value.
private final class Hand { var now = Steady(); func uses(_ t: Double, _ p: CGPoint, _ d: Steady.Did) -> Bool { now.uses(t, p, d) } }

@Test func aDownloadIsToldOfOnceItIsWhole() {
    let at = Date(timeIntervalSince1970: 1000)
    func i(_ n: Int, _ s: Double = 0) -> NewFiles.Is { .init(written: at.addingTimeInterval(s), bytes: n) }
    var f = NewFiles.Folder(name: "Downloads", was: ["old.txt": i(5)])
    var none = f.look(["old.txt": i(5)], now: at)
    #expect(none.isEmpty)
    none = f.look(["old.txt": i(5), "Unconfirmed 1.crdownload": i(100, 1)], now: at.addingTimeInterval(1))
    #expect(none.isEmpty)
    // It has its real name now, and began when the other one turned up.
    none = f.look(["old.txt": i(5), "map.zip": i(900, 9)], now: at.addingTimeInterval(9))
    #expect(none.isEmpty)
    let new = f.look(["old.txt": i(5), "map.zip": i(900, 9)], now: at.addingTimeInterval(9.4))
    #expect(new.map(\.name) == ["map.zip"] && new[0].since == at.addingTimeInterval(1) && !new[0].again)
    // Touched once more by the browser: nothing new. The old one written anew: that is.
    _ = f.look(["old.txt": i(8, 20), "map.zip": i(900, 10)], now: at.addingTimeInterval(20))
    let more = f.look(["old.txt": i(8, 20), "map.zip": i(900, 10)], now: at.addingTimeInterval(21))
    #expect(more.map(\.name) == ["old.txt"] && more[0].again)
    #expect(NewFiles.told(new).hasPrefix("A new file is in Downloads: map.zip ("))
    // Only what turned up right after a step is the task's.
    let step = (at, at.addingTimeInterval(1))
    #expect(NewFiles.isNear(at.addingTimeInterval(3), [step]) && !NewFiles.isNear(at.addingTimeInterval(30), [step]) && !NewFiles.isNear(at.addingTimeInterval(-9), [step]))
}

@Test func aPlanIsKeptAndTickedOff() {
    var (p, no) = Agent.plan(after: [], ["parts": ["save it", "close it"]])
    #expect(no == nil && p.map(\.text) == ["save it", "close it"])
    (p, no) = Agent.plan(after: p, ["done": [1]])
    #expect(p.map(\.done) == [true, false])
    (p, no) = Agent.plan(after: p, ["parts": ["save it", "send it", "close it"]])
    #expect(p.map(\.done) == [true, false, false])
    #expect(Agent.plan(after: [], ["parts": ["one"]]).no != nil && Agent.plan(after: [], ["done": [1]]).no != nil && Agent.plan(after: p, ["done": [9, "2"]]).plan.map(\.done) == [true, true, false])
}

@Test func whatWasExpectedHasToBeNewAndNoProblem() {
    #expect(Agent.cameTrue("Saved", before: ["Save", "Report"], now: ["Save", "Report", "Saved"]))
    #expect(!Agent.cameTrue("Saved", before: ["Saved at 9:41"], now: ["Saved at 9:41", "Saved"]))
    #expect(!Agent.cameTrue("Saved", before: ["Save"], now: ["Save"]))
    #expect(!Agent.cameTrue("Report", before: ["Save"], now: ["Report", "Couldn’t save it"]))
    #expect(!Agent.cameTrue("Saved", before: [], now: ["Nothing can be saved here until you have signed in to your account again"]))
}
