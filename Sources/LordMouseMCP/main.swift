import AppKit
import LordMouseCore

// lordmouse-mcp: lets Claude Code and other MCP clients use LordMouse.
//   claude mcp add lordmouse -- /Applications/LordMouse.app/Contents/MacOS/lordmouse-mcp
// It only passes requests to the running app. The app decides, asks the person first, and does the work.

setvbuf(stdout, nil, _IOLBF, 0)
let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "dev"
let known = ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"]

let printing = NSLock()
func send(_ obj: [String: Any]) {
    guard let d = try? JSONSerialization.data(withJSONObject: obj), let s = String(data: d, encoding: .utf8) else { return }
    printing.withLock { print(s) }
}
func log(_ s: String) { FileHandle.standardError.write(Data(("lordmouse-mcp: " + s + "\n").utf8)) }

let tools: [[String: Any]] = [
    [
        "name": "lordmouse_do",
        "description": """
        Ask LordMouse to do something in a Mac app, in plain words: "press Export", "turn on Wi-Fi", "search for flights to Rome", "what's the total?". \
        It works through the macOS Accessibility API, mostly without moving the pointer, using the AI the person chose in LordMouse. \
        To show the person something, it can draw on their screen: "circle Export", "draw a red arrow to the total saying “this one”", "clear the drawing". That presses nothing. \
        Before risky steps (sending, deleting, paying, quitting) and before typing words not in the request, LordMouse asks the person on screen, as far as they chose that in its settings; paying always asks. \
        Returns what happened, step by step.
        """,
        "inputSchema": ["type": "object", "properties": [
            "request": ["type": "string", "description": "What to do, as you'd say it to a person."],
            "app": ["type": "string", "description": "The app to do it in, by name, like Safari or System Settings. Opened if it isn't running. Defaults to the app in front."],
            "guide": ["type": "boolean", "description": "Only show the person where to click, with a ring and a caption on screen. Nothing is pressed."],
        ], "required": ["request"]],
        "annotations": ["title": "Do something on the Mac", "destructiveHint": true, "openWorldHint": true],
    ],
    [
        "name": "lordmouse_look",
        "description": "See what is in a Mac app's front window, as LordMouse reads it: its buttons, fields and other controls, and the text in the window. Also lists the other open apps.",
        "inputSchema": ["type": "object", "properties": [
            "app": ["type": "string", "description": "The app to look at, by name. Defaults to the app in front."],
            "picture": ["type": "boolean", "description": "Also return a picture of the app's front window. Only works if the person allowed screen pictures in LordMouse; password fields are blacked out."],
        ]],
        "annotations": ["title": "Look at an app", "readOnlyHint": true, "openWorldHint": false],
    ],
    [
        "name": "lordmouse_wait_for",
        "description": "Wait until something shows up or happens in a Mac app, like “the export finished” or the text “Upload complete”. Put exact text in quotes. Returns when it happens, or after the timeout.",
        "inputSchema": ["type": "object", "properties": [
            "condition": ["type": "string", "description": "What to wait for, in plain words. Exact text goes in quotes."],
            "app": ["type": "string", "description": "The app to watch, by name. Defaults to the app in front."],
            "timeout_seconds": ["type": "integer", "description": "How long to wait, up to 600. Default 120."],
        ], "required": ["condition"]],
        "annotations": ["title": "Wait for something", "readOnlyHint": true, "openWorldHint": false],
    ],
    [
        "name": "lordmouse_status",
        "description": "What LordMouse is doing right now: idle, working on a request (and which step), or waiting for the person to answer a question.",
        "inputSchema": ["type": "object", "properties": [:]],
        "annotations": ["title": "LordMouse status", "readOnlyHint": true, "openWorldHint": false],
    ],
    [
        "name": "lordmouse_stop",
        "description": "Stop what you asked LordMouse to do. Nothing more is pressed or typed. It can't stop what the person or another agent asked.",
        "inputSchema": ["type": "object", "properties": [:]],
        "annotations": ["title": "Stop LordMouse", "destructiveHint": false, "idempotentHint": true, "openWorldHint": false],
    ],
    [
        "name": "lordmouse_history",
        "description": "The requests you (this client) asked LordMouse to do recently, newest first, with what happened. Only the ones since you connected, unless the person connected this app in LordMouse Settings. Requests the person made themselves are never included.",
        "inputSchema": ["type": "object", "properties": ["limit": ["type": "integer", "description": "How many, up to 50. Default 10."]]],
        "annotations": ["title": "Your recent requests", "readOnlyHint": true, "openWorldHint": false],
    ],
]
let names = ["lordmouse_do": "do", "lordmouse_look": "look", "lordmouse_wait_for": "wait", "lordmouse_status": "status", "lordmouse_stop": "stop", "lordmouse_history": "history"]
/// Who is asking, as the client says in initialize, so the person sees "Cursor", not "an AI agent".
var client = ProcessInfo.processInfo.environment["CLAUDECODE"] != nil ? "Claude Code" : "An AI agent"
if let i = CommandLine.arguments.firstIndex(of: "--client"), i + 1 < CommandLine.arguments.count { client = CommandLine.arguments[i + 1] }

let line = BridgeLine()
func ask(_ req: [String: Any], sends: (Int) -> Bool = { _ in true }) -> (String, Bool, String?) {
    if let obj = line.ask(req, sends: sends) { return ((obj["text"] as? String) ?? "", (obj["ok"] as? Bool) ?? false, obj["image"] as? String) }
    return ("LordMouse isn't reachable. Open LordMouse, then in Settings > Connections turn on “Let AI agents use LordMouse”.", false, nil)
}

// As a command:  lordmouse "turn on dark mode"   lordmouse look Safari   lordmouse doctor
let words = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("--") }
if (CommandLine.arguments[0] as NSString).lastPathComponent == "lordmouse" || !words.isEmpty && !CommandLine.arguments.contains("--client") {
    exit(command(Array(CommandLine.arguments.dropFirst())))
}

func command(_ argv: [String]) -> Int32 {
    var a = argv
    func take(_ f: String) -> String? { guard let i = a.firstIndex(of: f), i + 1 < a.count else { return nil }; let v = a[i + 1]; a.removeSubrange(i...(i + 1)); return v }
    let app = take("--app"), guide = a.contains("--guide"); a.removeAll { $0 == "--guide" }
    client = "Terminal"
    let usage = """
    lordmouse "what to do"                Do something in the app in front (or --app Name). --guide only shows where.
    lordmouse look [App]                  What's in an app's window.
    lordmouse wait "condition" [seconds]  Wait for something to show up. Exact text goes in quotes.
    lordmouse status | stop               What LordMouse is doing; stop what you asked.
    lordmouse run "workflow name"         Run a saved workflow.
    lordmouse doctor                      Check that everything is set up.
    """
    guard let first = a.first else { print(usage); return 0 }
    var req: [String: Any] = ["client": client]
    if let app { req["app"] = app }
    switch first {
    case "help", "-h", "--help": print(usage); return 0
    case "doctor": return doctor()
    case "look": req["tool"] = "look"; if a.count > 1 { req["app"] = a[1...].joined(separator: " ") }
    case "status", "stop": req["tool"] = first
    // Every command is a new connection, and those see only their own requests.
    case "history": print("Your requests are in LordMouse: click the mouse in the menu bar, then History."); return 0
    case "wait":
        guard a.count > 1 else { print(usage); return 2 }
        req["tool"] = "wait"; req["condition"] = a[1]; if a.count > 2, let n = Int(a[2]) { req["timeout_seconds"] = n }
    case "run":
        guard a.count > 1 else { print(usage); return 2 }
        req["tool"] = "do"; req["request"] = "run " + a[1...].joined(separator: " ")
    default:
        req["tool"] = "do"; req["request"] = a.joined(separator: " "); if guide { req["guide"] = true }
    }
    // Only mention the question if the answer is slow in coming.
    let done = NSLock(); nonisolated(unsafe) var finished = false
    DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) {
        done.lock(); defer { done.unlock() }
        if !finished { FileHandle.standardError.write(Data("If LordMouse asks, allow Terminal there.\n".utf8)) }
    }
    let (text, ok, _) = ask(req)
    done.lock(); finished = true; done.unlock()
    print(text)
    return ok ? 0 : 1
}

func doctor() -> Int32 {
    var good = true
    func row(_ ok: Bool, _ s: String) { print((ok ? "✓ " : "✗ ") + s); if !ok { good = false } }
    let running = !NSRunningApplication.runningApplications(withBundleIdentifier: "app.lordmouse.mac").isEmpty
    row(running, running ? "LordMouse is open." : "LordMouse isn't open. Open it from Applications.")
    let socket = FileManager.default.fileExists(atPath: Bridge.path)
    row(socket, socket ? "“Let AI agents use LordMouse” is on." : "Turn on “Let AI agents use LordMouse” in LordMouse Settings > Connections.")
    if running, socket {
        let (text, ok, _) = ask(["tool": "doctor", "client": "Terminal"])
        if ok { print(text) } else { row(false, text) }
    }
    print(good ? "\nAll set." : "\nFix the ✗ lines, then run lordmouse doctor again.")
    return good ? 0 : 1
}

/// Requests take turns, away from the reading, so that a stop or a cancel is read while one runs.
let turns = DispatchQueue(label: "app.lordmouse.mcp.turns"), under = DispatchGroup()
/// What the client asked for and has no answer to yet.
final class Asked: @unchecked Sendable {
    enum Fate { case wanted, stopped, cancelled }
    private let lock = NSLock()
    private var fates: [String: Fate] = [:], running: String?, number: Int?
    func add(_ id: String) { lock.withLock { fates[id] = .wanted } }
    /// Its turn. What became of it meanwhile.
    func begins(_ id: String) -> Fate { lock.withLock { running = id; number = nil; return fates[id] ?? .wanted } }
    func ends(_ id: String) -> Fate { lock.withLock { running = nil; return fates.removeValue(forKey: id) ?? .wanted } }
    /// It goes to LordMouse now, by this number. Whether it is still wanted.
    func sends(_ id: String, _ n: Int) -> Bool { lock.withLock { guard fates[id] == .wanted else { return false }; number = n; return true } }
    /// Everything that waits for its turn is off. Whether there was any.
    func stop() -> Bool { lock.withLock { let left = fates.filter { $0.key != running && $0.value == .wanted }.map(\.key); for id in left { fates[id] = .stopped }; return !left.isEmpty } }
    /// The client wants no answer to this one any more. Its number, when LordMouse has it.
    func cancel(_ id: String) -> Int? { lock.withLock { guard fates[id] != nil else { return nil }; fates[id] = .cancelled; return running == id ? number : nil } }
}
let asked = Asked()

while let raw = readLine(strippingNewline: true) {
    guard !raw.isEmpty, let msg = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] else { continue }
    let method = msg["method"] as? String ?? ""
    let params = msg["params"] as? [String: Any] ?? [:]
    let key = ProcessInfo.processInfo.environment[AgentKeys.variable]      // from Connect in LordMouse Settings: which app this is
    guard let id = msg["id"] else {          // notifications need no answer
        // The person pressed Esc in their AI app, or it gave up waiting: LordMouse stops too.
        if method == "notifications/cancelled", let which = params["requestId"], let n = asked.cancel("\(which)") {
            // Only that one: another window of the same app may have LordMouse at work too.
            var req: [String: Any] = ["tool": "stop", "client": client, "of": n]; if let key { req["key"] = key }
            under.enter(); DispatchQueue.global().async { _ = ask(req); under.leave() }
        }
        continue
    }
    switch method {
    case "initialize":
        let asked = params["protocolVersion"] as? String ?? ""
        if !CommandLine.arguments.contains("--client"), let n = (params["clientInfo"] as? [String: Any])?["name"] as? String, !n.isEmpty {
            client = ["claude-code": "Claude Code", "claude-ai": "Claude", "cursor-vscode": "Cursor", "codex-mcp-client": "Codex", "opencode": "OpenCode",
                      "Visual Studio Code": "VS Code", "windsurf-client": "Windsurf"][n] ?? n
        }
        send(["jsonrpc": "2.0", "id": id, "result": [
            "protocolVersion": known.contains(asked) ? asked : "2025-06-18",
            "capabilities": ["tools": [:]],
            "serverInfo": ["name": "lordmouse", "title": "LordMouse", "version": version],
            "instructions": "LordMouse operates Mac apps for you. Use lordmouse_look to see an app, then lordmouse_do with a short plain request. Use lordmouse_wait_for to wait for something to finish. The person watches, and approves what their settings ask about; if they say no, don't try another way.",
        ]])
    case "ping":
        send(["jsonrpc": "2.0", "id": id, "result": [:]])
    case "tools/list":
        send(["jsonrpc": "2.0", "id": id, "result": ["tools": tools]])
    case "tools/call":
        let name = params["name"] as? String ?? ""
        let args = params["arguments"] as? [String: Any] ?? [:]
        guard let tool = names[name] else {
            send(["jsonrpc": "2.0", "id": id, "error": ["code": -32602, "message": "Unknown tool \(name)"]]); continue
        }
        var req: [String: Any] = ["tool": tool, "client": client]
        if let key { req["key"] = key }
        for k in ["app", "condition"] { if let v = args[k] as? String, !v.isEmpty { req[k] = v } }
        for k in ["guide", "picture"] { if let v = args[k] as? Bool { req[k] = v } }
        for k in ["timeout_seconds", "limit"] { if let v = args[k] as? NSNumber { req[k] = v.intValue } }
        if name == "lordmouse_do" {
            guard let r = args["request"] as? String, !r.trimmingCharacters(in: .whitespaces).isEmpty else {
                send(["jsonrpc": "2.0", "id": id, "result": ["content": [["type": "text", "text": "Say what to do in request."]], "isError": true]]); continue
            }
            req["request"] = r
        }
        func answer(_ text: String, _ ok: Bool, _ image: String? = nil) {
            var content: [[String: Any]] = [["type": "text", "text": text]]
            if let image { content.append(["type": "image", "data": image, "mimeType": "image/jpeg"]) }
            send(["jsonrpc": "2.0", "id": id, "result": ["content": content, "isError": !ok]])
        }
        let which = "\(id)", request = req
        if tool == "stop" || tool == "status" {
            let waited = tool == "stop" && asked.stop()
            under.enter()
            DispatchQueue.global().async { let (text, ok, _) = ask(request); if waited, !ok { answer("Stopped.", true) } else { answer(text, ok) }; under.leave() }
        } else {
            asked.add(which)
            turns.async(group: under) {
                switch asked.begins(which) {
                case .wanted:
                    let (text, ok, image) = ask(request) { asked.sends(which, $0) }
                    if asked.ends(which) != .cancelled { answer(text, ok, image) }
                case .stopped: _ = asked.ends(which); answer("Stopped before it began. Nothing was done.", false)
                case .cancelled: _ = asked.ends(which)
                }
            }
        }
    default:
        send(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Method not found: \(method)"]])
    }
}
// The last answers still go out, as when requests come from a file. Once nobody reads them, as after the AI app was closed or crashed,
// this ends, and LordMouse stops then.
while under.wait(timeout: .now() + 0.5) == .timedOut {
    var out = pollfd(fd: STDOUT_FILENO, events: Int16(POLLOUT), revents: 0)
    if poll(&out, 1, 0) > 0, out.revents & Int16(POLLHUP | POLLERR | POLLNVAL) != 0 { exit(0) }
}
