import AppKit

/// Pasting takes what was copied, perhaps in another app, into this one. Before an AI does that, the person sees what it is, so a
/// copied password or a private note can't end up in a page unseen. What a key or a button pastes, and what is copied: see `Live`.
enum Pasting {
    /// What is on the clipboard, and the number macOS gives each new thing there.
    struct Held { var what: Live.Copied, count: Int }
    /// The number tells whether it changed without reading it: macOS may tell the person when it is read.
    struct Board {
        var count: () -> Int = { NSPasteboard.general.changeCount }, what: () -> Live.Copied = { Live.copied() }
        func held() -> Held { let n = count(); return Held(what: what(), count: n) }
    }

    /// The question that shows it. What a password manager copied is never shown.
    static func question(_ held: Held, _ step: Said, app: String, frame: CGRect = .zero) -> Engine.Question {
        switch held.what {
        case .words(let t): .init(Step.paste(into: nil), app: app, frame: frame, detail: t)
        case .picture: .init(Step.paste(into: nil), app: app, frame: frame, detail: Said("A picture").text)
        case .secret: .init(Step.paste(into: nil), app: app, frame: frame, detail: Said("It was copied from a password manager, so LordMouse doesn't show it here.").text)
        case .other: .init(step, app: app, frame: frame)
        }
    }
    /// Whether it needs a yes. `theirs`: the person knows what it is, as they said those words or asked to paste, or this task copied it.
    /// A password manager's is always asked about.
    static func mustAsk(_ held: Held, theirs: Bool) -> Bool {
        if held.what == .secret { return true }
        return Policy.mustAsk(nil) || (!theirs && !Policy.goesAhead)
    }
}

extension Agent {
    /// Asks before what is on the clipboard goes into the app. Nil: go ahead. A voice AI's own page asks by itself: see `Live.Seat`.
    /// Nothing is pasted in a password field, whoever asks and whether by a key, a button or a menu, as with the tools that write.
    func askToPaste(_ call: Cloud.Call, pid: pid_t) async -> Done? {
        pasteAsked = false
        var c: Control?, step: Said
        switch call.name {
        case "keys":
            guard let k = call.string("keys").flatMap(KeyCombo.canonical), Live.pastes(keys: k), !Policy.forbiddenKeys.contains(k) else { return nil }
            step = Step.keys(k, times: min(max(call.int("times") ?? 1, 1), 50))
        case "press":
            guard let it = call.int("id").flatMap({ controls[$0] }), !it.isField, it.enabled, Live.pastes(it) else { return nil }
            c = it; step = Step.press(it, how: call.string("how") ?? "press")
        case "click":
            guard sees, let shot = shotNow(pid), let x = call.int("x"), let y = call.int("y"), let it = under(shot.screenPoint(x: Double(x), y: Double(y)), pid), !it.isField, Live.pastes(it) else { return nil }
            c = it; step = Step.press(it, how: "press")
        default: return nil
        }
        if Self.cursorInPassword(pid) { return password() }
        guard asksToPaste, !dryRun else { return nil }
        let was = clipboard.held()
        // In an address bar "Paste and Go" opens it at once.
        let site: URL? = if case .words(let t) = was.what, inBar(nil, pid) != nil { strange(t, pid) } else { nil }
        guard Pasting.mustAsk(was, theirs: theirsToPaste(was)) || site != nil else { return nil }
        if let c { onTarget(c.frame) }
        if !(await confirm(Pasting.question(was, step, app: Self.name(pid), frame: c?.frame ?? .zero))) { return cancelled() }
        if toldMore { return Self.overtaken }
        if clipboard.count() != was.count { return Done(text: "Not done: something else was copied while the user was asked. Decide again from the new look.", error: true) }
        // While it asked, the cursor may have gone to another box.
        if Self.cursorInPassword(pid) { return password() }
        pasteAsked = true
        if let site { visited(site) }
        return nil
    }
    /// Never for another program's AI, whose account of what was said can't be checked.
    private func theirsToPaste(_ held: Pasting.Held) -> Bool {
        if copiedHere == held.count { return true }
        guard fromPerson else { return false }
        if case .words(let t) = held.what, said(t) { return true }
        return Live.pastes(goal)
    }
    /// Whether a step may put something on the clipboard for the task: then the person needn't be shown that when it is pasted.
    static func copies(_ call: Cloud.Call) -> Bool {
        switch call.name {
        case "picture", "copy", "press", "click": true
        case "keys": call.string("keys").flatMap(KeyCombo.canonical).map { $0.contains("cmd") && ($0.hasSuffix("+c") || $0.hasSuffix("+x")) } ?? false
        default: false
        }
    }
}
