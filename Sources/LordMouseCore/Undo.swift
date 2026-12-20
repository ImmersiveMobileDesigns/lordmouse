import AppKit
import ApplicationServices

/// What LordMouse itself changed lately, so "undo that" can take it back. Kept in memory for an hour and never written
/// down: it holds words that stood in a text box before. What the person did by hand is never in here.
///
/// Where it can, LordMouse puts things back itself, and only while they are still as it left them. Words it puts in a box
/// through Accessibility aren't in the app's own Undo at all, so ⌘Z would take back something older instead.
/// For the rest there is the app's own Undo, and only when the app shows that this step is what it would take back.
public final class Journal: @unchecked Sendable {
    /// Tests put their own here, so they don't see each other's.
    @TaskLocal public static var shared = Journal()
    /// Nothing is noted while something is being taken back, or inside a step that is noted already.
    @TaskLocal static var off = false

    /// The app something happened in.
    struct Place: @unchecked Sendable {
        let pid: pid_t
        private let app: NSRunningApplication?
        let name: String
        init(_ pid: pid_t) { self.pid = pid; app = NSRunningApplication(processIdentifier: pid); name = Agent.name(pid) }
        var closed: Bool { app?.isTerminated ?? (kill(pid, 0) != 0) }
    }
    struct Change: Identifiable, @unchecked Sendable {
        let id = UUID()
        /// In the past: "Typed “hello” in Subject". More than one when steps came too fast after each other to tell apart in the app's Undo.
        var parts: [Said]
        let place: Place
        var way: Way
        /// It only moved around: scrolling, opening, choosing a row. Taken back only when the request did nothing else.
        var minor = false
        var at = Date()
        var what: Said { Engine.list(parts) }
        init(what: Said, place: Place, way: Way, minor: Bool = false) { parts = [what]; self.place = place; self.way = way; self.minor = minor }
    }
    enum Way {
        case text(Written)
        /// A checkbox or switch, and what it said before and after.
        case value(Control, was: String, now: String)
        /// One of several, and which one was chosen before.
        case choice(Control, was: Control)
        case bar(AXUIElement, was: Double)
        case scroll(Language.Direction, inside: CGRect?)
        /// An app that wasn't open before.
        case quit(NSRunningApplication)
        /// Another app was in front before.
        case front(NSRunningApplication)
        case own(Own)
        /// Something of LordMouse's own. False when it isn't there any more.
        case call(@Sendable () async -> Bool)
        /// Nothing takes it back, and why, when there is more to say.
        case never(Said? = nil)
    }
    /// Words LordMouse put in a box.
    struct Written {
        let box: AXUIElement, control: Control, typed: String
        /// What stood in the box, only when all of it was replaced.
        let old: String?
        /// The box as it was and as LordMouse left it, for comparing only.
        let before: Int, after: Int
        /// Where the words went and what they took the place of, when they were added to a longer text.
        let spot: CFRange?, cut: String
        /// They went in as keys or by pasting, so the app's own Undo knows them.
        let keyed: Bool
        let web: Bool
    }
    /// Something only the app's own Undo could take back.
    struct Own {
        /// The Undo command before the step, and once the app had time to bring it up to date.
        var before: Item?, after: Item?
        /// The window and the box the app was in, then and after. Each has an Undo of its own: a step that closes a window can bring up an older one.
        var from = Spot(), to: Spot?
        var count = 1
        /// It sent, paid, deleted or closed something.
        var risky = false
    }
    struct Spot: Equatable {
        var window: AXUIElement?, box: AXUIElement?
        init(_ pid: pid_t? = nil) { if let pid { window = Screen.window(pid); box = Screen.focused(pid) } }
    }
    /// Edit > Undo: "Undo Move of “a.txt”", and whether it can be chosen.
    struct Item: Equatable, Sendable { var title: String, on: Bool }

    struct Group: Identifiable { let id: UUID, agentID: String?; var changes: [Change] }
    private let lock = NSLock()
    private var groups: [Group] = []
    private var undone = Date.distantPast
    static let keeps: TimeInterval = 3600

    // MARK: noting

    static var noting: Bool { !off && !Run.current.guide }

    func add(_ c: Change) {
        guard Self.noting else { return }
        let run = Run.current
        lock.lock()
        prune()
        if let i = groups.lastIndex(where: { $0.id == run.id }) {
            // So soon after the last one that the app's Undo command was still an old one: both count as one step of several parts.
            if case .own(let new) = c.way, var last = groups[i].changes.last, case .own(var was) = last.way, last.place.pid == c.place.pid, c.at.timeIntervalSince(last.at) < Self.slow {
                was.count += 1; was.after = nil; was.to = nil; was.risky = was.risky || new.risky
                last.way = .own(was); last.at = c.at
                if last.parts.last != c.parts.last { last.parts += c.parts }
                groups[i].changes[groups[i].changes.count - 1] = last
            } else { groups[i].changes.append(c) }
            groups.append(groups.remove(at: i))
        } else { groups.append(Group(id: run.id, agentID: run.agentID, changes: [c])) }
        if groups.count > 20 { groups.removeFirst(groups.count - 20) }
        let id = groups.last?.changes.last?.id
        lock.unlock()
        if case .own = c.way, let id { settle(id, c.place.pid, c.at) }
    }
    /// An app brings its Undo command up to date about once a second, so what it says right after a step is old.
    static let slow: TimeInterval = 1.2
    private func settle(_ id: UUID, _ pid: pid_t, _ at: Date) {
        Task.detached { [weak self] in
            try? await Task.sleep(for: .seconds(Self.slow))
            guard let self, let c = self.change(id), c.at == at else { return }      // it went on
            let now = Self.undoCommand(pid)?.item, spot = Spot(pid)
            self.edit(id) { if case .own(var o) = $0.way { o.after = now; o.to = spot; $0.way = .own(o) } }
        }
    }
    func change(_ id: UUID) -> Change? { lock.lock(); defer { lock.unlock() }; return groups.lazy.flatMap(\.changes).first { $0.id == id } }
    private func edit(_ id: UUID, _ how: (inout Change) -> Void) {
        lock.lock(); defer { lock.unlock() }
        for i in groups.indices { if let k = groups[i].changes.firstIndex(where: { $0.id == id }) { how(&groups[i].changes[k]) } }
    }
    /// When another request last did something for the app's own Undo. Steps of this one are told apart by `add`.
    private func lastOwn(_ pid: pid_t) -> Date {
        lock.lock(); defer { lock.unlock() }
        return groups.lazy.filter { $0.id != Run.current.id }.flatMap(\.changes).filter { if case .own = $0.way { $0.place.pid == pid } else { false } }.map(\.at).max() ?? .distantPast
    }
    /// Taken back, or found to be gone.
    func drop(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        for i in groups.indices { groups[i].changes.removeAll { $0.id == id } }
        groups.removeAll { $0.changes.isEmpty }
    }
    public func drop(group id: UUID) { lock.lock(); defer { lock.unlock() }; groups.removeAll { $0.id == id } }
    public func clear() { lock.lock(); defer { lock.unlock() }; groups = [] }
    private func prune() {
        let from = Date().addingTimeInterval(-Self.keeps)
        groups.removeAll { ($0.changes.last?.at ?? .distantPast) < from }
    }

    /// The last requests that changed something, newest first. An AI agent only learns of its own.
    func recent(for run: Run = .current) -> [Group] {
        lock.lock(); defer { lock.unlock() }
        prune()
        let all = groups.reversed()
        return run.fromPerson ? Array(all) : run.agentID == nil ? [] : all.filter { $0.agentID == run.agentID }
    }

    /// What the button would take back: the newest request, when there is something in it that LordMouse is sure about. In the person's words.
    public func offers() async -> (run: UUID, what: String)? {
        guard let g = recent(for: Run()).first else { return nil }
        for c in g.changes.reversed() where !c.minor && !c.place.closed {
            switch c.way {
            case .never, .quit, .front: continue
            case .own:
                let now = await Self.freshCommand(c.place.pid, since: c.at)
                guard let c = change(c.id), case .own(let o) = c.way, o.verdict(now: now, in: Screen.window(c.place.pid)) == .sure else { continue }
            default: break
            }
            return (g.id, c.what.text)
        }
        return nil
    }

    // MARK: the app's own Undo

    /// The command with ⌘Z in the app's menus, whatever it is called there.
    static func undoCommand(_ pid: pid_t) -> (ref: AXUIElement, item: Item)? {
        guard let bar = Screen.element(Screen.application(pid), "AXMenuBar") else { return nil }
        let names = ["AXTitle", "AXEnabled", "AXMenuItemCmdChar", "AXMenuItemCmdModifiers"] as CFArray
        // Not the Apple menu, nor the app's own.
        for top in Screen.node(bar).children.dropFirst(2) {
            for menu in Screen.node(top).children { for i in Screen.node(menu).children {
                var out: CFArray?
                guard AXUIElementCopyMultipleAttributeValues(i, names, AXCopyMultipleAttributeOptions(), &out) == .success, let v = out as? [AnyObject], v.count == 4,
                      (v[2] as? String)?.uppercased() == "Z", (v[3] as? NSNumber)?.intValue == 0 else { continue }
                return (i, Item(title: v[0] as? String ?? "", on: (v[1] as? NSNumber)?.boolValue ?? false))
            } }
        }
        return nil
    }
    /// The same, once it had time to catch up with what happened at `at` and with the last Undo.
    static func freshCommand(_ pid: pid_t, since at: Date) async -> Item? {
        try? await Task.sleep(for: .seconds(max(0, slow + 0.1 - Date().timeIntervalSince(max(at, shared.undone)))))
        return undoCommand(pid)?.item
    }
    /// Chooses it, which works while the app is behind others. ⌘Z where there is no such command, or it may not know yet that it can be chosen.
    static func pressUndo(_ pid: pid_t) -> Bool {
        shared.undone = Date()
        if let u = undoCommand(pid), u.item.on {
            let r = AXUIElementPerformAction(u.ref, "AXPress" as CFString)
            return r == .success || r == .cannotComplete
        }
        return Hands.key("cmd+z", pid: pid)
    }

    // MARK: noting a step around the step itself

    /// Keys that change nothing, or that are Undo themselves.
    static let quiet: Set<String> = KeyCombo.set(["tab", "shift+tab", "esc", "pageup", "pagedown", "home", "end", "cmd+c", "cmd+a", "cmd+z", "cmd+shift+z", "cmd+f", "cmd+g", "cmd+shift+g"]
        + ["up", "down", "left", "right"].flatMap { k in ["", "shift+", "cmd+", "opt+", "shift+cmd+", "shift+opt+"].map { $0 + k } })

    /// A step that only the app's own Undo could take back.
    static func own(_ what: Said, pid: pid_t, risky: Bool = false, minor: Bool = false, _ body: () async throws -> Outcome) async rethrows -> Outcome {
        guard noting else { return try await body() }
        // Right after another request or an Undo, the app's command is still an old one.
        let before = minor ? nil : await freshCommand(pid, since: shared.lastOwn(pid)), from = minor ? Spot() : Spot(pid)
        let o = try await $off.withValue(true) { try await body() }
        if case .failed = o { return o }
        shared.add(Change(what: what, place: Place(pid), way: minor ? .never() : .own(Own(before: before, from: from, risky: risky)), minor: minor))
        return o
    }

    /// Pressing something, whatever it is.
    static func press(_ c: Control, how: String, pid: pid_t, _ body: () async throws -> Outcome) async throws -> Outcome {
        // The cursor in a box, or a menu that opens, changes nothing yet.
        if !noting || c.isField || how == "right" || ["PopUpButton", "MenuButton"].contains(c.role) { return try await body() }
        let what = Said("Pressed \(c.named)"), place = Place(pid)
        if how == "press", let ref = c.ref {
            if ["CheckBox", "Switch", "DisclosureTriangle"].contains(c.role) {
                let was = Screen.node(ref).value
                let o = try await $off.withValue(true) { try await body() }
                if case .failed = o { return o }
                let now = Screen.node(ref).value
                if now != was, !was.isEmpty { shared.add(Change(what: what, place: place, way: .value(c, was: was, now: now), minor: c.role == "DisclosureTriangle")); return o }
                shared.add(Change(what: what, place: place, way: .never()))
                return o
            }
            if c.role == "RadioButton", let was = chosen(beside: ref), !CFEqual(was.ref, ref) {
                let o = try await $off.withValue(true) { try await body() }
                if case .failed = o { return o }
                shared.add(Change(what: what, place: place, way: .choice(c, was: was), minor: was.role == "Tab"))
                return o
            }
        }
        // Undo and Redo in the menu are no step of their own.
        if c.isMenu, let ref = c.ref, (Screen.attribute(ref, "AXMenuItemCmdChar") as? String)?.uppercased() == "Z" { return try await body() }
        return try await own(what, pid: pid, risky: Risk.reason(c, request: "", written: Agent.cursorHasWords(pid)) != nil,
                             minor: how == "press" && ["Row", "Cell", "Tab", "Text", "Image", "Link"].contains(c.role) && Risk.reason(c, request: "") == nil, body)
    }
    /// Which one of a group of radio buttons or tabs is chosen.
    private static func chosen(beside ref: AXUIElement) -> Control? {
        guard let group = Screen.element(ref, "AXParent") else { return nil }
        for e in Screen.node(group).children {
            let n = Screen.node(e)
            if n.role == "AXRadioButton", n.value == "1" { return Control(ref: e, role: Screen.node(group).role == "AXTabGroup" ? "Tab" : "RadioButton", label: Screen.name(n), value: "1", frame: n.frame) }
        }
        return nil
    }

    static func keys(_ combo: String, pid: pid_t, _ body: () async -> Outcome) async -> Outcome {
        guard let k = KeyCombo.canonical(combo), !quiet.contains(k) else { return await body() }
        return await own(Said("Pressed \(combo)"), pid: pid, risky: Policy.riskyKeys.contains(k) || (Policy.returnKeys.contains(k) && !Agent.cursorInSearch(pid)), body)
    }

    static func open(_ t: Finder_.Target, inFront: Bool = true, anew: Bool = false) async -> (Outcome, pid_t?) {
        guard noting else { return await Finder_.open(t, inFront: inFront, anew: anew) }
        let front = NSWorkspace.shared.frontmostApplication
        var running = false
        if case .app(let url) = t { running = NSWorkspace.shared.runningApplications.contains { $0.bundleURL?.standardizedFileURL == url.standardizedFileURL } }
        let (o, pid) = await Finder_.open(t, inFront: inFront, anew: anew)
        guard o.ok, let pid else { return (o, pid) }
        var way = Way.never()
        if case .app = t, let app = NSRunningApplication(processIdentifier: pid) {
            if !running { way = .quit(app) } else if let front, front.processIdentifier != pid, front.processIdentifier != getpid() { way = .front(front) }
        }
        shared.add(Change(what: o.said, place: Place(pid), way: way, minor: true))
        return (o, pid)
    }

    /// Something of LordMouse's own, like a note it keeps.
    public static func note(_ what: Said, back: @escaping @Sendable () async -> Bool) {
        shared.add(Change(what: what, place: Place(getpid()), way: .call(back)))
    }
    /// Something small that LordMouse did in an app without its Undo, like scrolling or making a window smaller. `back`: what takes it back, if anything does.
    public static func small(_ what: Said, pid: pid_t, back: (@Sendable () async -> Bool)? = nil) {
        shared.add(Change(what: what, place: Place(pid), way: back.map { Way.call($0) } ?? Way.never(), minor: true))
    }

    /// What is on the clipboard now, to put back later. Nil when it is too big to keep, or a password that its app wants gone again soon.
    static func clipboard() -> (@Sendable () async -> Bool)? {
        let pb = NSPasteboard.general, secret = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"]
        var kept: [[NSPasteboard.PasteboardType: Data]] = [], size = 0
        for item in pb.pasteboardItems ?? [] {
            if item.types.contains(where: { secret.contains($0.rawValue) }) { return nil }
            var one: [NSPasteboard.PasteboardType: Data] = [:]
            for t in item.types { if let d = item.data(forType: t) { one[t] = d; size += d.count }; if size > 20_000_000 { return nil } }
            kept.append(one)
        }
        let all = kept
        return { @Sendable in
            let pb = NSPasteboard.general
            pb.clearContents()
            return all.isEmpty || pb.writeObjects(all.map { one in let i = NSPasteboardItem(); for (t, d) in one { i.setData(d, forType: t) }; return i })
        }
    }

    static func contents(_ e: AXUIElement) -> String { let n = Screen.node(e); return n.value.isEmpty ? Screen.text(in: n.children) : n.value }
}

extension Journal.Own {
    enum Verdict { case sure, unsure, changed, no }
    /// Whether the app's Undo, as it is now, would take back this step.
    func verdict(now: Journal.Item?, in window: AXUIElement? = nil) -> Verdict {
        guard let now, now.on else { return .no }
        if let after, after != now { return .changed }      // something else was done there since
        if let to, to.window != window { return .changed }
        guard before != nil, before != now else { return risky ? .no : .unsure }      // had a deletion been something to undo, the command would say so
        return to == nil || to == from ? .sure : .unsure
    }
}

// MARK: taking it back

extension Engine {
    /// How taking one thing back went.
    enum Back { case done, no(Said?), unsure(Said), cancelled, stopped }

    /// "Undo that" takes back what LordMouse did for the last request, wherever that was. "Undo" on its own is also what people
    /// say for ⌘Z, so it does so only when nothing has happened in this app since, and is ⌘Z otherwise.
    func takeBack(that: Bool, pid: pid_t) async -> (Outcome, String, pid_t?) {
        let journal = Journal.shared, mine = Run.current.fromPerson, recent = journal.recent()
        var group = recent.first
        if !that, let g = group {
            group = g.changes.last { !$0.minor }.map { $0.place.pid == pid && isAsLeft($0) } == true ? g : nil
        }
        guard let group else {
            if !mine, that { return (.failed("There’s nothing of yours to take back."), "instant", nil) }
            if let no = Policy.refusal(pid) { return (.failed(no), "", nil) }
            if Agent.mustAsk(keys: "cmd+z", pid), !(await confirm(.init(Step.keys("cmd+z"), app: appName(pid), frame: .zero))) { return (.failed("Cancelled."), "instant", nil) }
            return (await Hands.pressKeys("cmd+z", pid: pid), "instant", nil)
        }
        let main = group.changes.contains { !$0.minor }, all = group.changes.filter { !main || !$0.minor }
        // With "Ask before everything", once for all of it.
        if Policy.mustAsk(nil), let last = all.last, !(await confirm(.init(action: "Take back: \(Self.list(all.reversed().map(\.what)).words)", app: last.place.name, frame: .zero, risky: false))) {
            return (Task.isCancelled ? .stopped : .failed("Cancelled. Nothing was taken back."), "instant", nil)
        }
        var did: [Said] = [], left: [Said] = [], why: Said?, asks: (Journal.Change, Said)?
        for c in all.reversed() {
            if Task.isCancelled { return (.stopped, "", nil) }
            let back: Back
            if case .call = c.way { back = await one(c) }
            else if c.place.closed { back = .no(Said("\(c.place.name) has closed since.")) }
            else if let no = Policy.refusal(c.place.pid) { back = .no(no) }
            else { onStep(Said("Taking back: \(c.what.words)…"), true); back = await one(c) }
            switch back {
            case .done: did.append(c.what); journal.drop(c.id)
            case .no(let reason): left.append(c.what); why = why ?? reason
            case .unsure(let reason): left.append(c.what); asks = asks ?? (c, reason)
            case .cancelled:
                if did.isEmpty { return (.failed("Cancelled. Nothing was taken back."), "instant", nil) }
                left.append(c.what)
            case .stopped: return (.stopped, "", nil)
            }
        }
        // Nothing LordMouse is sure about. The app may still offer an Undo that fits, and the person can tell.
        if did.isEmpty, mine, let c = asks?.0 ?? all.last, !c.place.closed, Policy.refusal(c.place.pid) == nil, let o = await askFor(c, asks?.1) {
            if !o.wasStopped { journal.drop(group: group.id) }
            return (o, "instant", nil)
        }
        journal.drop(group: group.id)
        if left.isEmpty { return (.worked("Took back: \(Self.list(did).words)"), "instant", nil) }
        if !did.isEmpty { return (.nothingChanged(Said("Took back: \(Self.list(did).words). Not taken back: \(Self.list(left).words).").then(why)), "instant", nil) }
        // The one before stays, and the person is told what it is before they ask for it.
        let before = recent.dropFirst().first?.changes.last { !$0.minor }.flatMap { c in switch c.way { case .text, .value, .choice, .call: c.what; default: nil } }
        return (.failed(Said("I can’t take this back: \(Self.list(left).words).").then(why).then(before.map { b in Said("Before that: \(b.words). Say “undo that” again to take that back.") })), "instant", nil)
    }

    /// Up to four of them, then how many more.
    static func list(_ all: [Said]) -> Said {
        let shown = all.count > 4 ? Array(all.prefix(3)) : all, more = all.count - shown.count
        return Said(name: { let s = shown.map(\.words).joined(separator: "; "); return more == 0 ? s : Said("\(s); and \(more) more").words }())
    }

    /// Nothing has touched it since LordMouse did, as far as can be told. What can't be told counts for two minutes.
    private func isAsLeft(_ c: Journal.Change) -> Bool {
        let lately = Date().timeIntervalSince(c.at) < 120
        switch c.way {
        case .text(let w): return Journal.contents(w.box).hashValue == w.after
        case .value(let b, _, let now): return b.ref.map { Screen.node($0).value == now } ?? false
        case .choice(let b, _): return b.ref.map { Screen.node($0).value == "1" } ?? false
        case .own(let o):
            switch o.verdict(now: Journal.undoCommand(c.place.pid)?.item, in: Screen.window(c.place.pid)) { case .sure: return true; case .changed: return false; case .unsure, .no: return lately }
        default: return lately
        }
    }

    private func one(_ c: Journal.Change) async -> Back {
        await Journal.$off.withValue(true) {
            let pid = c.place.pid
            func gone(_ x: Control) -> Back { .no(Said("\(x.named) isn’t there any more.")) }
            switch c.way {
            case .never(let why): return .no(why)
            case .call(let back): return await back() ? .done : .no(Said("It’s gone already."))
            case .front(let app): return app.isTerminated ? .no(nil) : app.activate() ? .done : .no(nil)
            case .scroll(let d, let part): return await Hands.scroll(d, pid: pid, inside: part).ok ? .done : .no(nil)
            case .bar(let bar, let was):
                Hands.setBar(bar, was)
                return await Hands.wait(0.5) { abs(((Screen.attribute(bar, "AXValue") as? NSNumber)?.doubleValue ?? -9) - was) < 0.01 } ? .done : .no(nil)
            case .quit(let app):
                if app.isTerminated { return .done }
                if Policy.mustAsk(keys: "cmd+q"), !(await confirm(.init(action: "Quit \(c.place.name)", app: c.place.name, frame: .zero, risky: false))) { return Task.isCancelled ? .stopped : .cancelled }
                app.terminate()
                return await Hands.wait(4) { app.isTerminated } ? .done : .no(Said("\(c.place.name) is still open. It may be asking something first."))
            case .value(let box, let was, let now):
                guard let ref = box.ref, Screen.nowAt(box) != nil else { return gone(box) }
                let v = Screen.node(ref).value
                if v == was { return .done }
                guard v == now else { return .no(Said("It has changed again since, so I left it.")) }
                return await again(box, pid) { Screen.node(ref).value == was }
            case .choice(_, let was):
                guard let ref = was.ref, Screen.nowAt(was) != nil else { return gone(was) }
                if Screen.node(ref).value == "1" { return .done }
                return await again(was, pid) { Screen.node(ref).value == "1" }
            case .text(let w): return await one(w, pid)
            case .own(let o): return await one(o, c, pid)
            }
        }
    }

    /// Presses something to put it back as it was, by the same rules as any press. That it was off before needs no question.
    private func again(_ box: Control, _ pid: pid_t, _ done: @escaping () -> Bool) async -> Back {
        if let no = Policy.forbidden(box) { return .no(no) }
        let why = Risk.reason(box, request: "")
        if why != nil, Policy.mustAsk(why, box), !(await confirm(.init(Step.press(box), app: appName(pid), frame: box.frame))) { return Task.isCancelled ? .stopped : .cancelled }
        onTarget(box.frame)
        let o = await Result { try await hands(box, "press", pid) }
        if await Hands.wait(1, until: done) { return .done }
        if case .success(let o) = o, !o.ok { return .no(o.said) }
        return .no(nil)
    }

    private func one(_ w: Journal.Written, _ pid: pid_t) async -> Back {
        var box = w.box, v: CFTypeRef?
        // A page may have put a fresh copy of the box in its place.
        if AXUIElementCopyAttributeValue(box, kAXRoleAttribute as CFString, &v) == .invalidUIElement {
            guard w.web, let f = Screen.focused(pid), Screen.name(Screen.node(f)) == w.control.label else { return .no(Said("\(w.control.named) isn’t there any more.")) }
            box = f
        }
        func now() -> Int { Journal.contents(box).hashValue }
        if now() == w.before { return .done }
        let changed = Back.no(Said("The text in \(w.control.named) has changed since, so I left it."))
        if w.keyed {
            guard now() == w.after else { return changed }
            AXUIElementSetAttributeValue(box, "AXFocused" as CFString, kCFBooleanTrue)
            // Undo goes to where the cursor is. Anywhere else, it would take back something of the person's.
            let frame = Screen.node(box).frame
            guard await Hands.wait(0.8, until: { Screen.focused(pid).map { f in
                let n = Screen.node(f)
                return CFEqual(f, box) || Control.fieldRoles.contains(String(n.role.dropFirst(2))) && frame.contains(CGPoint(x: n.frame.midX, y: n.frame.midY))
            } ?? false }) else { return .no(nil) }
            // What was typed at one go can be a few steps for the app.
            for _ in 0..<6 {
                if Task.isCancelled { return .stopped }
                let v = now()
                guard Journal.pressUndo(pid), await Hands.wait(0.8, until: { now() != v }) else { break }
                if now() == w.before { return .done }
            }
            if let old = w.old, !old.isEmpty { _ = await Hands.type(old, into: w.control, pid: pid) }
            return now() == w.before ? .done : .no(Said("I pressed Undo, but \(w.control.named) isn’t quite as it was. Please check it."))
        }
        if let old = w.old {
            guard now() == w.after else { return changed }
            AXUIElementSetAttributeValue(box, "AXValue" as CFString, old as CFString)
            return await Hands.wait(0.6) { now() == w.before } ? .done : .no(nil)
        }
        // Only the words LordMouse added go, so nothing else in the text loses its look. They may have moved since.
        let text = Screen.node(box).value as NSString, length = (w.typed as NSString).length
        func holds(_ at: Int) -> Bool { at >= 0 && at + length <= text.length && text.substring(with: NSRange(location: at, length: length)) == w.typed }
        var at = w.spot.map(\.location) ?? -1
        if !holds(at) {
            let first = text.range(of: w.typed)
            guard first.location != NSNotFound, text.range(of: w.typed, options: .backwards).location == first.location else { return changed }
            at = first.location
        }
        var range = CFRange(location: at, length: length)
        guard let r = AXValueCreate(.cfRange, &range) else { return .no(nil) }
        let goal = text.replacingCharacters(in: NSRange(location: at, length: length), with: w.cut)
        AXUIElementSetAttributeValue(box, "AXSelectedTextRange" as CFString, r)
        AXUIElementSetAttributeValue(box, "AXSelectedText" as CFString, w.cut as CFString)
        return await Hands.wait(0.6) { Screen.node(box).value == goal } ? .done : .no(nil)
    }

    /// Through the app's own Undo, once for every step it made of this one.
    private func one(_ o: Journal.Own, _ c: Journal.Change, _ pid: pid_t) async -> Back {
        let now = await Journal.freshCommand(pid, since: c.at)
        if Task.isCancelled { return .stopped }
        // By now it is known what the command said right after the step.
        guard case .own(let o) = Journal.shared.change(c.id)?.way else { return .no(nil) }
        switch o.verdict(now: now, in: Screen.window(pid)) {
        case .no: return .no(Said("\(c.place.name) has no Undo for it."))
        case .changed: return .unsure(Said("Something else changed in \(c.place.name) after this: \(c.what.words). Its Undo may take that back instead."))
        case .unsure: return .unsure(Said("\(c.place.name) doesn’t say what its Undo takes back. I did this: \(c.what.words). It may take back something you did instead."))
        case .sure: break
        }
        for n in 1...max(1, min(o.count, 20)) {
            let before = Screen.fingerprint(pid)
            guard Journal.pressUndo(pid) else { return n > 1 ? .done : .no(nil) }
            _ = await Hands.wait(o.count == 1 ? 1.5 : 0.5) { Screen.fingerprint(pid) != before }
            if n == o.count { break }
            // Never one more than it takes: the next would be something the person did.
            let left = await Journal.freshCommand(pid, since: c.at)
            if Task.isCancelled { return .stopped }
            if left == o.before || left?.on != true { break }
        }
        return .done
    }

    /// The app has an Undo, on screen or in its menu, and nothing says it is the right one. So the person decides.
    private func askFor(_ c: Journal.Change, _ doubt: Said?) async -> Outcome? {
        guard case .own(let o) = Journal.shared.change(c.id)?.way ?? c.way else { return nil }
        let pid = c.place.pid
        let doubt = doubt ?? Said("\(c.place.name) doesn’t say what its Undo takes back. I did this: \(c.what.words). It may take back something you did instead.")
        // "Message sent. Undo": the app's own offer, right after the step.
        let offer = Date().timeIntervalSince(c.at) < 120 ? await Screen.settled(pid).controls.first { $0.visible && $0.enabled && ["Button", "Link"].contains($0.role) && Self.saysUndo($0.leaf) } : nil
        let command = Journal.undoCommand(pid)
        guard offer != nil || (command?.item.on == true && (!o.risky || o.before != command?.item)) else { return nil }
        guard await confirm(.init(action: "Press \(offer?.named ?? command!.item.title) in \(c.place.name)", app: c.place.name, frame: offer?.frame ?? .zero, detail: doubt.text, risky: false)) else {
            return Task.isCancelled ? .stopped : .failed("Cancelled. Nothing was taken back.")
        }
        return await Journal.$off.withValue(true) {
            if let offer {
                do { return try await hands(offer, "press", pid) }
                catch { return .failed("\(offer.named) isn’t there any more.") }      // it goes by itself after a few seconds
            }
            let before = Screen.fingerprint(pid)
            guard Journal.pressUndo(pid) else { return .failed("\(c.place.name) has no Undo for it.") }
            return await Hands.wait(1.5) { Screen.fingerprint(pid) != before } ? .worked("Pressed Undo in \(c.place.name)") : .nothingChanged("I pressed Undo in \(c.place.name), but I didn’t see anything change.")
        }
    }

    /// What apps call it, in the languages LordMouse speaks. A word that also means Cancel counts too: this only leads to a question.
    static func saysUndo(_ label: String) -> Bool {
        let l = RiskWords.spell(label)
        return undoNames.contains { l == $0 || l.hasPrefix($0 + " ") && l.count < $0.count + 12 }
    }
    private static let undoNames = ["undo", "rückgängig", "deshacer", "annuler", "पूर्ववत", "annulla", "元に戻す", "取り消す", "取り消し", "실행 취소", "실행취소", "ongedaan maken", "desfazer", "撤销", "撤消"].map(RiskWords.spell)
}
