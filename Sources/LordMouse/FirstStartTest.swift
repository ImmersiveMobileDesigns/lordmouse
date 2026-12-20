#if DEBUG
import AppKit
import LordMouseCore
import ServiceManagement

/// LORDMOUSE_FIRSTSTART=dir: LordMouse starts as it does for a person, but nobody sees it, and it asks macOS for nothing: that is only written down.
/// Says in dir/start.json what came of it, goes to the Setup step in LORDMOUSE_FIRSTSTART_GO like the person would, and quits. Only from a script that
/// gives it a bundle with an identifier of its own.
@MainActor func firstStartTest(_ m: Model, _ dir: String) async {
    let e = ProcessInfo.processInfo.environment
    try? await Task.sleep(for: .seconds(3))      // what comes by itself after a start has come by then
    // What is done wrong on purpose, to see that it is noticed. The window can be told by macOS, and by nobody's eyes.
    let wrong = e["LORDMOUSE_FIRSTSTART_BREAK"], speck = NSWindow(contentRect: .init(x: 40, y: 40, width: 4, height: 4), styleMask: .borderless, backing: .buffered, defer: false)
    if wrong == "asks" { m.askAccessibility() }
    if wrong == "window" { speck.isReleasedWhenClosed = false; speck.alphaValue = 0.01; speck.ignoresMouseEvents = true; speck.orderBack(nil); try? await Task.sleep(for: .milliseconds(200)) }
    let mine = ((CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []).filter { w in
        let size = (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
        return w[kCGWindowOwnerPID as String] as? pid_t == getpid() && (w[kCGWindowAlpha as String] as? Double ?? 1) > 0 && size.width > 1 && size.height > 1
    }
    let said: [String: Any] = ["id": Bundle.main.bundleIdentifier ?? "", "pid": Int(getpid()), "new": NewMac.started, "setup": m.setup?.isVisible == true ? m.guide.step.rawValue : -1, "asked": Pretended.asked,
                               "seen": mine.count, "login": SMAppService.mainApp.status == .enabled]
    if let step = e["LORDMOUSE_FIRSTSTART_GO"].flatMap(Int.init).flatMap(SetupStep.init) { m.guide.step = step }
    try? JSONSerialization.data(withJSONObject: said, options: .sortedKeys).write(to: URL(fileURLWithPath: dir + "/start.json"), options: .atomic)
    NSApp.terminate(nil)
}
#endif
