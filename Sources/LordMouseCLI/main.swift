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
    wake.onWake = { rest, _, _ in got = rest }
    if args.contains("aloud") { wake.mind(.aloud); wake.onStop = { _ in print("a plain stop") } }      // as while a task runs that was asked for out loud
    if args.contains("try") { wake.tryOut(true); wake.onOther = { print("heard instead: “\($0)”, can stand for it: \(Wake.canLearn($0))") } }
    let chunk = AVAudioFrameCount(audio.processingFormat.sampleRate / 20)
    while audio.framePosition < audio.length {
        let b = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: chunk)!
        try audio.read(into: b); wake.hear(b); try await Task.sleep(for: .milliseconds(50))
    }
    for _ in 0..<40 where got == nil { try await Task.sleep(for: .milliseconds(100)) }
    print(got.map { "woke: “\($0)”" } ?? "didn't wake")
    exit(got == nil ? 1 : 0)
}
if let file = option("--listen") {           // plays a recording as a hands-free conversation: each phrase, and what it means while idle and while a task runs
    let voice = Voice(), audio = try AVAudioFile(forReading: URL(fileURLWithPath: file)), hints = ["stop", "wait", "carry on", "yes", "no", "that’s all"] + args
    nonisolated(unsafe) var partial = ""
    voice.onText = { partial = $0 }
    try await voice.begin(hints: hints)
    let playing = Task {
        while audio.framePosition < audio.length {
            let b = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.processingFormat.sampleRate / 20))!
            try audio.read(into: b); voice.feed(b); try await Task.sleep(for: .milliseconds(50))
        }
        return Date()
    }
    var last = "", since = Date(), ended = false
    while !ended {
        try await Task.sleep(for: .milliseconds(100))
        if partial != last { last = partial; since = Date() }
        ended = audio.framePosition >= audio.length && Date().timeIntervalSince(since) > 2.5
        guard !last.isEmpty, voice.phraseOver(pause: 1.2, sinceWords: Date().timeIntervalSince(since)) else { continue }
        partial = ""; last = ""
        let (said, sure) = try await voice.next(hints: hints)
        since = Date(); ended = false
        print("“\(said)” sure \((sure * 100).rounded() / 100)  idle: \(Talk.route(.idle, said, speaking: "", own: false, sure: sure))  working: \(Talk.route(.working, said, speaking: "", own: false, sure: sure))")
    }
    _ = try await playing.value
    await voice.cancel()
    exit(0)
}
if let file = option("--picture") {          // reads the words in a picture file as in a window that names nothing, and says how long it took: --picture shot.png [--scale 2] [--again 5] press Load Game
    let scale = Double(option("--scale") ?? "2")!, again = Int(option("--again") ?? "1")!, words = args.joined(separator: " ")
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: file) as CFURL, nil), let picture = CGImageSourceCreateImageAtIndex(source, 0, nil) else { print("no picture there"); exit(2) }
    var r = try await Sight.tryOut(picture, scale: scale, for: words)
    for _ in 0..<again {
        let t = Date()
        r = try await Sight.tryOut(picture, scale: scale, for: words)
        print("\(Int(Date().timeIntervalSince(t) * 1000)) ms, \(r.read.count) words read in \(picture.width) x \(picture.height) pixels")
    }
    for c in r.found.isEmpty ? r.read : r.found { print("  \(Int(c.frame.midX)),\(Int(c.frame.midY))  \(c.label)") }
    exit(r.found.isEmpty ? 1 : 0)
}
let dry = flag("--dry-run"), yes = flag("--yes"), list = flag("--list"), menus = flag("--menus"), bundle = option("--app"), talk = Double(option("--talk") ?? "0")!, front = flag("--front")
guard let pid = option("--pid").flatMap({ pid_t($0) }) ?? bundle.map({ NSRunningApplication.runningApplications(withBundleIdentifier: $0).first?.processIdentifier }) ?? NSWorkspace.shared.frontmostApplication?.processIdentifier else { print("That app isn't running."); exit(2) }
guard AXIsProcessTrusted() else { print("Allow your terminal under System Settings > Privacy & Security > Accessibility."); exit(2) }
if flag("--text") {                          // what the window really says, for checking results
    var stack = Screen.window(pid).map { [$0] } ?? []
    while let e = stack.popLast() { if Screen.attribute(e, "AXRole") as? String == "AXStaticText", let v = Screen.attribute(e, "AXValue") as? String { print(v) }; stack += (Screen.attribute(e, "AXChildren") as? [AXUIElement]) ?? [] }
    exit(0)
}
if flag("--times") {                         // how long each way of reading the window takes, and how much it found. No words from the window.
    func timed(_ what: String, _ f: () async -> String) async { let t = Date(); let r = await f(); print("\(what): \(Int(Date().timeIntervalSince(t) * 1000)) ms, \(r)") }
    func kinds(_ c: [Control]) -> String { Dictionary(grouping: c, by: \.role).map { "\($0.value.count) \($0.key)" }.sorted().joined(separator: ", ") }
    Screen.wake(pid)
    await timed("controls") { let c = Screen.controls(pid); return "\(c.count) found: \(kinds(c))" }
    await timed("everything") { let v = await Screen.everything(pid); return "\(v.controls.count) found: \(kinds(v.controls)); not read: \(v.left.rows) of \(v.left.of) rows\(v.left.early ? ", stopped early" : "")" }
    await timed("text") { "\(Screen.text(pid, limit: 6000).count) characters" }
    await timed("fingerprint") { "\(Screen.fingerprint(pid) == Screen.fingerprint(pid) ? "steady" : "changing")" }
    await timed("password fields") { "\(Screen.secureFrames(pid).count) found" }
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
    a.dryRun = dry; a.sees = see && Eyes.allowed; a.reads = a.sees
    a.confirm = { q in print("  ASKS FIRST: \(q.action) in \(q.app)? -> \(yes ? "yes" : "no")"); return yes }
    a.onStep = { s, _ in print("  … \(s.text)") }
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
if flag("--see") { _ = NSApplication.shared; engine.sees = Eyes.allowed }          // may read the words in a picture of the window, for an app that names nothing
engine.confirm = { q in print("  ASKS FIRST: \(q.action) in \(q.app)? -> \(yes ? "yes" : "no")"); return yes }
if front { NSRunningApplication(processIdentifier: pid)?.activate(); try? await Task.sleep(for: .milliseconds(700)) }
engine.prepare(pid: pid)
try? await Task.sleep(for: .seconds(talk))      // stands in for the time spent speaking
let r = await engine.run(args.joined(separator: " "), pid: pid)
for s in r.steps { print("\(s.outcome.ok ? "ok  " : "FAIL") \(s.ms) ms  \(s.request)  ->  \(s.outcome.message)  [\(s.how)]") }
exit(r.ok ? 0 : 1)
