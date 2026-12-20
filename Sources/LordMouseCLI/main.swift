import AppKit
import AVFoundation
import LordMouseCore

// lordmouse-cli --app com.apple.calculator [--dry-run] [--yes] "press 5 then press plus"
var args = Array(CommandLine.arguments.dropFirst())
func flag(_ n: String) -> Bool { if let i = args.firstIndex(of: n) { args.remove(at: i); return true }; return false }
func option(_ n: String) -> String? { guard let i = args.firstIndex(of: n), i + 1 < args.count else { return nil }; let v = args[i + 1]; args.removeSubrange(i...(i + 1)); return v }
if let path = option("--bench") { await bench(path, sets: args); exit(0) }
if let bundle = option("--recall") {         // saves an app's window to screen memory, then searches it: --recall <bundle id> words…
    Recall.on = true
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { print("not running"); exit(2) }
    print("saved:", Recall.shared.capture(app.processIdentifier), "again:", Recall.shared.capture(app.processIdentifier))
    for h in Recall.shared.search(args.joined(separator: " ")) { print(h.app, "|", h.title, "|", h.snippet) }
    Recall.on = false
    exit(0)
}
if let file = option("--wake") {             // plays a recording into the wake-phrase listener
    let wake = Wake(), audio = try AVAudioFile(forReading: URL(fileURLWithPath: file))
    nonisolated(unsafe) var got: String?
    wake.onWake = { got = $0 }
    let chunk = AVAudioFrameCount(audio.processingFormat.sampleRate / 20)
    while audio.framePosition < audio.length {
        let b = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: chunk)!
        try audio.read(into: b); wake.hear(b); try await Task.sleep(for: .milliseconds(50))
    }
    for _ in 0..<40 where got == nil { try await Task.sleep(for: .milliseconds(100)) }
    print(got.map { "woke: “\($0)”" } ?? "didn't wake")
    exit(got == nil ? 1 : 0)
}
let dry = flag("--dry-run"), yes = flag("--yes"), list = flag("--list"), menus = flag("--menus"), bundle = option("--app"), talk = Double(option("--talk") ?? "0")!, front = flag("--front")
guard let pid = option("--pid").flatMap({ pid_t($0) }) ?? bundle.map({ NSRunningApplication.runningApplications(withBundleIdentifier: $0).first?.processIdentifier }) ?? NSWorkspace.shared.frontmostApplication?.processIdentifier else { print("That app isn't running."); exit(2) }
guard AXIsProcessTrusted() else { print("Allow your terminal under System Settings > Privacy & Security > Accessibility."); exit(2) }
if flag("--text") {                          // what the window really says, for checking results
    var stack = Screen.window(pid).map { [$0] } ?? []
    while let e = stack.popLast() { if Screen.attribute(e, "AXRole") as? String == "AXStaticText", let v = Screen.attribute(e, "AXValue") as? String { print(v) }; stack += (Screen.attribute(e, "AXChildren") as? [AXUIElement]) ?? [] }
    exit(0)
}
if list || menus {
    Screen.wake(pid)
    let t = Date(), c = menus ? Screen.menus(pid) : Screen.controls(pid)
    print("\(c.count) controls in \(Int(Date().timeIntervalSince(t) * 1000)) ms"); c.forEach { print("  \($0.role)  \($0.label)") }
    exit(0)
}
if let file = option("--voice") {          // plays a recording through the same path as the microphone
    let voice = Voice(), audio = try AVAudioFile(forReading: URL(fileURLWithPath: file)), engine = Engine()
    engine.dryRun = dry; engine.prepare(pid: pid)
    try await voice.begin(hints: engine.controlNames())
    while audio.framePosition < audio.length {
        let b = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.processingFormat.sampleRate / 20))!
        try audio.read(into: b); voice.feed(b); try await Task.sleep(for: .milliseconds(50))
    }
    let end = Date(), said = try await voice.finish(), heard = Date().timeIntervalSince(end) * 1000
    let r = await engine.run(said, pid: pid)
    print("“\(said)” heard in \(Int(heard)) ms; done \(Int(Date().timeIntervalSince(end) * 1000)) ms after speech ended: \(r.steps.map(\.outcome.message).joined(separator: "; "))")
    exit(r.ok ? 0 : 1)
}
if let words = option("--say") {             // speaks a reply; --silent for tests
    let mouth = await Mouth()
    if flag("--silent") { await MainActor.run { mouth.volume = 0 } }
    let t = Date()
    await mouth.say(words)
    print("spoke \(words.split(separator: " ").count) words in \(Int(Date().timeIntervalSince(t) * 1000)) ms")
    let s = Date()
    Task { @MainActor in try? await Task.sleep(for: .milliseconds(300)); mouth.stop() }
    await mouth.say("This sentence is long enough that it will be cut off before it finishes, to test stopping.")
    print("stopped after \(Int(Date().timeIntervalSince(s) * 1000)) ms")
    exit(0)
}
if flag("--agent") {                       // the multi-step agent with a cloud AI: --provider claude|openAI|... --model M --url U (key from LORDMOUSE_KEY_<PROVIDER>)
    let p = Cloud.Provider(rawValue: option("--provider") ?? "claude") ?? .claude
    let model = option("--model") ?? p.defaultModel, url = option("--url") ?? "", see = flag("--see"), then = option("--then")
    if see { _ = NSApplication.shared }          // screen capture needs a window-server connection
    let a = Agent(Cloud(.init(provider: p, model: model, baseURL: url, key: Keys.get(p))))
    a.dryRun = dry; a.sees = see && Eyes.allowed
    a.confirm = { q in print("  ASKS FIRST: \(q.action) in \(q.app)? -> \(yes ? "yes" : "no")"); return yes }
    a.onStep = { print("  … \($0)") }
    a.onSay = { print("  SAYS: \($0)") }
    let t = Date()
    let out = await a.run(args.joined(separator: " "), pid: pid)
    for o in out { print("\(o.ok ? "ok  " : "FAIL") \(o.message)") }
    var all = out
    if let then {                              // a follow-up in the same conversation
        print("then: \(then)")
        let more = await a.run(then, pid: pid, continuing: true)
        for o in more { print("\(o.ok ? "ok  " : "FAIL") \(o.message)") }
        all += more
    }
    print("\(Int(Date().timeIntervalSince(t) * 1000)) ms")
    exit(!all.isEmpty && all.allSatisfy(\.ok) ? 0 : 1)
}
guard !args.isEmpty else { print("usage: lordmouse-cli --app BUNDLE_ID [--dry-run] [--yes] [--list] [--menus] \"request\""); exit(2) }
let engine = Engine()
engine.dryRun = dry
engine.confirm = { q in print("  ASKS FIRST: \(q.action) in \(q.app)? -> \(yes ? "yes" : "no")"); return yes }
if front { NSRunningApplication(processIdentifier: pid)?.activate(); try? await Task.sleep(for: .milliseconds(700)) }
engine.prepare(pid: pid)
try? await Task.sleep(for: .seconds(talk))      // stands in for the time spent speaking
let r = await engine.run(args.joined(separator: " "), pid: pid)
for s in r.steps { print("\(s.outcome.ok ? "ok  " : "FAIL") \(s.ms) ms  \(s.request)  ->  \(s.outcome.message)  [\(s.how)]") }
exit(r.ok ? 0 : 1)
