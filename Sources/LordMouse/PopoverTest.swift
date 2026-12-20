#if DEBUG
import AppKit
import LordMouseCore

/// LORDMOUSE_SETUPTEST=dir LORDMOUSE_SETUPONLY=popover: when a held key lets go, in an app that nobody sees (LORDMOUSE_PID, a small
/// practice app of ours). Holds no key: it only asks what is asked while one is held.
@MainActor func popoverTest() async {
    guard let pid = ProcessInfo.processInfo.environment["LORDMOUSE_PID"].flatMap({ pid_t($0) }) else { print("FAIL no LORDMOUSE_PID"); return }
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
    func press(_ name: String) { if let c = Screen.read(pid).controls.first(where: { $0.label == name }), let r = c.ref { AXUIElementPerformAction(r, "AXPress" as CFString) } else { print("FAIL no button", name) } }
    /// Asked as often as while a key is held. Nil: it stayed down all the time.
    func letsGo(_ may: () -> Bool, within s: Double) async -> Double? {
        let from = Date()
        while Date().timeIntervalSince(from) < s { if !may() { return Date().timeIntervalSince(from) }; try? await Task.sleep(for: .milliseconds(33)) }
        return nil
    }
    let quiet = QuickHands.watch(pid), t = Date()
    for _ in 0..<50 { _ = quiet() }
    print("      each look takes \(Int(Date().timeIntervalSince(t) * 20)) ms")
    check("nothing comes up: the key stays down", await letsGo(quiet, within: 1) == nil)
    let tip = QuickHands.watch(pid); press("Tip")
    check("a window like a tooltip comes up: it stays down", await letsGo(tip, within: 1.5) == nil)
    let window = Screen.window(pid), held = QuickHands.watch(pid); press("More")
    let after = await letsGo(held, within: 2)
    check("a popover on a button comes up: it lets go", after != nil); if let after { print("      after \(Int(after * 1000)) ms") }
    check("though it is the same window, and that lists no box", Screen.window(pid).map { w in window.map { CFEqual($0, w) } == true && Screen.boxes(on: w) == 0 } == true)
    check("held once it is open: it stays down", await letsGo(QuickHands.watch(pid), within: 1) == nil)
}
#endif
