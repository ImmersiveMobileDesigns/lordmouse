import Foundation
import Testing
@testable import LordMouseCore

private func c(_ l: String, _ role: String = "Button") -> Control { Control(role: role, label: l) }

@Test func aNumberIsAlsoAKey() {
    for s in ["press 7", "Press seven.", "hit 7", "drücke sieben", "pulsa siete"] { #expect(Language.digitKey(s) == "7", "\(s)") }
    for s in ["press Save", "press 42", "press ten", "7", "type 7", "press number 7 on the list"] { #expect(Language.digitKey(s) == nil, "\(s)") }
    // Still the button first.
    #expect(Language.instant("press 5") == nil)
}
extension PolicyTests {
@Test func aNumberKeyIsPressedOnlyWhenNothingIsCalledThat() async {
    let e = Engine(), pid: pid_t = 999_999
    e.confirm = { _ in false }
    let was = Preferences.ask
    defer { Preferences.ask = was }
    Preferences.ask = .everything
    // Asks for the key, and the answer is no.
    #expect(await e.perform("press 7", pid: pid, controls: [c("Save")]).0 == .failed("Cancelled."))
    e.hands = { _, _, _ in .worked("Pressed it") }
    e.confirm = { _ in true }
    #expect(await e.perform("press 7", pid: pid, controls: [c("7")]).0 == .worked("Pressed it"))
}
}

@Test func foldersGoByMoreNames() {
    let apps = ["music": URL(fileURLWithPath: "/System/Applications/Music.app"), "home": URL(fileURLWithPath: "/System/Applications/Home.app")], home = FileManager.default.homeDirectoryForCurrentUser
    func opened(_ s: String) -> Finder_.Target? { if case .open(let what)? = Language.instant(s) { return Finder_.resolve(what, apps: apps) }; return nil }
    func folder(_ d: FileManager.SearchPathDirectory) -> Finder_.Target { .folder(FileManager.default.urls(for: d, in: .userDomainMask)[0]) }
    for s in ["open videos", "open the videos folder", "open my movies"] { #expect(opened(s) == folder(.moviesDirectory), "\(s)") }
    for s in ["open my downloads", "open downloads folder", "go to the downloads folder"] { #expect(opened(s) == folder(.downloadsDirectory), "\(s)") }
    #expect(opened("open the photos folder") == folder(.picturesDirectory) && opened("open pictures folder") == folder(.picturesDirectory))
    #expect(opened("open my home folder") == .folder(home) && opened("open user folder") == .folder(home) && Finder_.Target.folder(home).name == "home folder")
    // The apps called Music and Home, unless the word folder was said.
    #expect(opened("open music") == .app(apps["music"]!) && opened("open home") == .app(apps["home"]!) && opened("open the music folder") == folder(.musicDirectory))
    #expect(Finder_.resolve("my downloads", apps: apps) == folder(.downloadsDirectory))
}

@Test func lordMousesOwnSettings() {
    for (s, tab) in [("LordMouse settings", 0), ("the LordMouse app settings", 0), ("lord mouse preferences", 0), ("voice settings in LordMouse", 0), ("LordMouse shortcut settings", 0), ("LordMouse privacy settings", 7), ("LordMouse safety", 2),
                     ("LordMouse apps settings", 3), ("LordMouse's memory settings", 4), ("LordMouse workflows", 5), ("LordMouse AI settings", 1), ("LordMouse updates", 7), ("LordMouse phone settings", 6)] {
        #expect(Finder_.ownSettings(s) == tab, "\(s)")
        #expect(Finder_.resolve(s, apps: [:]) == .own(tab), "\(s)")
    }
    for s in ["LordMouse", "LordMouse invoices", "LordMouse website prices", "voice settings", "settings", "lordmouse.com"] { #expect(Finder_.ownSettings(s) == nil, "\(s)") }
    #expect(Language.instant("open voice settings in LordMouse") == .open("voice settings in LordMouse"))
}
@MainActor @Test func onlyThePersonIsShownTheOwnSettings() async {
    var shown: [Int] = []
    Finder_.showOwn = { shown.append($0) }
    defer { Finder_.showOwn = nil }
    let agent = Run(agent: 1)
    #expect(await Run.$current.withValue(agent) { !(await Finder_.open(.own(4))).0.ok } && shown.isEmpty)
    #expect(await Finder_.open(.own(4)).0.ok && shown == [4])
}

@Test func screenMemoryIsSearchedHoweverItIsSaid() {
    for s in ["search for invoice in my screen memory", "look for invoice in screen memory", "find invoice in the screen memory", "search my screen memory for invoice"] { #expect(Language.instant(s) == .recall("invoice"), "\(s)") }
    #expect(Language.instant("search for invoice") == .search("invoice"))
}

@Test func numbersAreForTheNextRequestOnly() async {
    let e = Engine()
    final class Drawn: @unchecked Sendable { var gone = 0 }
    let d = Drawn()
    e.onNumbers = { if $0.isEmpty { d.gone += 1 } }
    e.numbered = [c("Save"), c("Print")]
    for s in ["number 2", "show numbers", "hide numbers"] { e.clearNumbers(before: Language.steps(s)); #expect(e.numbered.count == 2 && d.gone == 0, "\(s)") }
    e.clearNumbers(before: Language.steps("scroll down"))
    #expect(e.numbered.isEmpty && d.gone == 1)
    e.clearNumbers(before: Language.steps("scroll down"))
    #expect(d.gone == 1)
}

@Test func someRequestsNeedNoWindow() {
    let apps = ["notes": URL(fileURLWithPath: "/System/Applications/Notes.app")]
    for s in ["open Notes", "volume up", "mute", "pause the music", "lock my Mac", "open Notes and type hello", "volume up and open Notes"] { #expect(Engine.needsNoWindow(s, apps: apps), "\(s)") }
    for s in ["press Save", "type hello", "press cmd+w", "scroll down", "volume up and press Save", "open the second email", "what does it say?", "next tab", ""] { #expect(!Engine.needsNoWindow(s, apps: apps), "\(s)") }
}

@Test func nothingFollowsLockingTheMac() async {
    let e = Engine()
    e.confirm = { _ in true }
    let r = await e.run("lock my Mac and open Notes", pid: 999_999)
    // In tests nothing is really locked.
    #expect(r.steps.count == 2 && r.steps[0].outcome.ok && r.steps[1].outcome == .nothingChanged("I didn’t do the rest after that."), "\(r.steps.map(\.outcome.english))")
}

@Test func quittingIsMoreThanClosingTheWindow() {
    for s in ["quit the app", "quit this app", "exit the program"] { #expect(Quick.order(s)?.act == .window(.quit, nil), "\(s)") }
    for s in ["close the app", "close the window", "exit the window", "shut the app"] { #expect(Quick.order(s)?.act == .window(.close, nil), "\(s)") }
    #expect(Quick.order("quit Google Chrome")?.act == .window(.quit, "Google Chrome") && Quick.order("quit the Notes app")?.act == .window(.quit, "Notes"))
    for s in ["quit", "quit it", "quit everything", "quit LordMouse", "close Chrome", "quit scrolling"] { #expect(Quick.order(s).map { if case .window(.quit, _) = $0.act { true } else { false } } != true, "\(s)") }
    #expect(Quick.closesWindow("quit the app") && !Quick.leadsToAWindow("quit Notes") && Quick.needsNoWindow("quit Notes"))
}
@Test func windowsAndAppsAreDifferentThings() {
    for s in ["switch window", "previous window", "go back to the last window", "switch windows"] { #expect(Quick.order(s)?.act == .backWindow, "\(s)") }
    for s in ["previous app", "switch apps", "alt tab", "go back to the last app"] { #expect(Quick.order(s)?.act == .back, "\(s)") }
    #expect(Quick.leadsToAWindow("switch window"))
    #expect(Quick.meansTheBrowser("Browser") && Quick.meansTheBrowser("web browser") && !Quick.meansTheBrowser("Brave Browser"))
    #expect(Quick.order("minimize the browser")?.act == .window(.minimize, "browser") && Quick.order("switch to the browser")?.act == .front("browser"))
}
