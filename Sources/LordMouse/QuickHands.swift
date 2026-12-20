import AppKit
import LordMouseCore

/// Carries out the plain commands of `Quick`: scrolling, tabs, the volume, windows, the pointer and held keys. It asks macOS directly,
/// without an AI, a picture or a look through the whole window. The rules are the ordinary ones: apps and websites LordMouse stays out
/// of, password fields, keys it never presses, and what asks first.
///
/// `run` gives nil for what it can't be sure of. Then nothing was done, and the request goes the ordinary way.
/// Its functions are async and not on the main actor, so no wait in here holds the app up.
final class QuickHands: @unchecked Sendable {
    /// What came of it, and the app to go on in.
    struct Done {
        let outcome: Outcome, pid: pid_t
        /// The window it was about is gone, and another one may be in front.
        let closed: Bool
        init(_ outcome: Outcome, _ pid: pid_t, closed: Bool = false) { self.outcome = outcome; self.pid = pid; self.closed = closed }
    }

    /// Asks the person.
    var confirm: @Sendable (Engine.Question) async -> Bool = { _ in false }
    /// LordMouse's own panel is at this point of the screen.
    var covers: @Sendable (CGPoint) async -> Bool = { _ in false }
    /// LordMouse itself is using the microphone.
    var listens: @Sendable () async -> Bool = { false }
    /// These keys are held from now on. None: they were let go.
    var onHold: @Sendable ([String]) -> Void = { _ in }

    /// `said`: its words. "Mute the sound" says more than "mute".
    func run(_ q: Quick, said: String = "", pid: pid_t, lasting: Bool) async -> Done? {
        switch q.act {
        // About the Mac, not about an app.
        case .volume(let by): return await loudness(.by(by * q.times), pid)
        case .level(let to): return await loudness(.to(to), pid)
        case .sound(let on): return await sound(on, said, pid)
        case .which(let u): return Done(.answer(Self.question(u)), pid)
        // It may have ended by itself a moment ago.
        case .halt: return Done(.worked("Nothing is scrolling."), pid)
        case .release: return Done(.worked("Nothing is being held."), pid)
        case .front(let name):
            guard let a = app(called: name) else { return nil }
            return await front(a, from: pid)
        case .back: return await back(pid)
        case .backWindow: return await backWindow(pid)
        // These look at the app under the pointer themselves.
        case .click(let button, let count): return await click(button, count, pid)
        case .drag(let way, let by): return await drag(way, by, pid)
        case .point(let way, let by): return await point(way, by * q.times, pid)
        case .pointAt(let place): return await point(at: place, pid)
        case .window(let what, let name):
            var of = pid
            if let name { guard let a = app(called: name) else { return nil }; of = a.processIdentifier }
            if let no = refused(of) { return no }
            return Screen.blocked(of) ? nil : await window(what, of)
        case .scroll, .edge, .glide, .tab, .hold: break
        }
        if let no = refused(pid) { return no }
        if Screen.blocked(pid) { return nil }
        // Behind the person's windows their pointer and keyboard are left alone: the ordinary way scrolls without them.
        if Behind.on, !isFront(pid) { switch q.act { case .scroll, .edge, .glide, .hold: return nil; default: break } }
        switch q.act {
        case .scroll(let way, let far): return await scroll(way, far, q.times, pid)
        case .edge(let top): return await edge(top: top, pid)
        // In a workflow the next step has to come, so there it is one page.
        case .glide(let way, let speed): return lasting ? await glide(way ?? .down, speed ?? .usual, pid) : await scroll(way ?? .down, .usual, 1, pid)
        case .tab(let t): return await tab(t, q.times, pid)
        case .hold(let keys, let seconds): return lasting ? await hold(keys, seconds, pid) : nil
        default: return nil
        }
    }

    /// What is asked back. Words with a capital are the answers it offers.
    static func question(_ u: Quick.Unsure) -> Said {
        switch u {
        case .volume: Said("How loud? Say Up, Down, Mute, or a number up to 100.")
        case .window: Said("Where to? Say Left, Right, Top, Bottom, Center, or the other screen.")
        case .pointer: Said("Where to? Say Up, Down, Left, Right, or the Center.")
        case .drag: Said("Which way? Say Up, Down, Left or Right, or say what to drag and where to.")
        }
    }

    private func refused(_ pid: pid_t) -> Done? {
        guard let no = Policy.refusal(pid) else { return nil }
        return Done(.failed(no), pid)
    }
    private func name(_ pid: pid_t) -> String { NSRunningApplication(processIdentifier: pid)?.localizedName ?? String(localized: "this app") }
    /// The question before a step that does no harm, for a person who wants to approve every step.
    private func calm(_ what: Said, _ pid: pid_t) async -> Bool {
        if !Policy.mustAsk(nil) { return true }
        return await confirm(.init(what, app: name(pid), frame: .zero, risky: false))
    }
    private func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
    /// Looks every 40 milliseconds until it is so.
    private func soon(_ ms: Int, _ so: () async -> Bool) async -> Bool {
        let until = Date().addingTimeInterval(Double(ms) / 1000)
        while true {
            if await so() { return true }
            if Task.isCancelled || Date() >= until { return false }
            await pause(40)
        }
    }

    // MARK: what goes on until it is stopped

    private struct Going { var way = Quick.Way.down, speed = Quick.Speed.usual, holds: [String] = [], over = false }
    private let lock = NSLock()
    private var going: Going?
    /// The keys that are down now, in the order they were pressed. "mouse" is the left button.
    private var down: [String] = []

    @discardableResult
    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }
    private func current() -> Going? { locked { going } }
    private func begin(_ g: Going) { locked { going = g } }
    /// A page is scrolling by itself, or something is held.
    var goesOn: Bool { locked { going.map { !$0.over } ?? false } }
    var holds: Bool { locked { going.map { !$0.over && !$0.holds.isEmpty } ?? false } }

    /// What words mean for what is going on now.
    enum Beside {
        /// They were about it.
        case taken
        /// Something small to do meanwhile.
        case also(Quick)
        /// It has ended, and this comes next.
        case next
    }
    func hear(_ said: String) -> Beside {
        guard let g = current(), !g.over else { return .next }
        let n = Language.norm(Language.clean(said))
        let q: Quick? = ["faster", "slower"].contains(n) ? Quick(.glide(nil, n == "faster" ? .fast : .slow)) : Quick.order(said, after: .unfinished)
        let holding = !g.holds.isEmpty
        switch q?.act {
        case .halt?, .release?: end(); return .taken
        case .glide(let way, let speed)? where !holding:
            locked { if let way { going?.way = way }; if let speed { going?.speed = speed } }
            return .taken
        case .scroll(let way, _)? where !holding: locked { going?.way = way }; return .taken
        case .volume?, .level?, .sound?: return .also(q!)
        case .point?, .pointAt?, .scroll?: if holding { return .also(q!) }
        case .click?: if holding, !g.holds.contains("mouse") { return .also(q!) }
        default: break
        }
        end()
        return .next
    }
    /// Ends it and lets go of every key. Safe at any time, also when nothing is held.
    func end() {
        locked { going?.over = true }
        letGo()
    }

    private func finish() { letGo(); locked { going = nil } }

    // MARK: scrolling

    /// A place in the app where the wheel turns it, and where the pointer was if it had to go there.
    private struct Spot { var at: CGPoint, from: CGPoint?, bar: AXUIElement?, thing: AXUIElement?, frame: CGRect, shown: CGFloat }

    /// At the pointer, if that is over the app. Else at a part of the window that nothing covers.
    private func spot(_ way: Quick.Way, _ pid: pid_t) async -> Spot? {
        guard let win = Screen.window(pid), let here = pointer else { return nil }
        let f = Screen.frame(win)
        guard f.width > 40, f.height > 40 else { return nil }
        var free: [CGPoint] = []
        if await isOpen(here, f, pid) { free.append(here) }
        for (x, y) in [(0.5, 0.5), (0.5, 0.3), (0.5, 0.75), (0.7, 0.5), (0.25, 0.5)] as [(CGFloat, CGFloat)] {
            let p = CGPoint(x: f.minX + f.width * x, y: f.minY + f.height * y)
            if await isOpen(p, f, pid) { free.append(p); break }
        }
        guard var at = free.first else { return nil }
        var thing = Screen.control(at: at, in: pid)?.ref, bar = self.bar(around: thing, way)
        // The pointer is on a toolbar or a menu, say, and the middle of the window is what scrolls.
        if bar == nil, free.count > 1, let other = Screen.control(at: free[1], in: pid)?.ref, let its = self.bar(around: other, way) { at = free[1]; thing = other; bar = its }
        let from: CGPoint? = at == here ? nil : here
        if from != nil { mouse(.mouseMoved, at); await pause(20) }
        let area = bar.flatMap { Screen.element($0, "AXParent") }.map(Screen.frame) ?? f
        let shown = way.x == 0 ? area.height : area.width
        return Spot(at: at, from: from, bar: bar, thing: thing, frame: thing.map(Screen.frame) ?? .zero, shown: shown > 40 ? shown : f.height)
    }
    private func isOpen(_ p: CGPoint, _ window: CGRect, _ pid: pid_t) async -> Bool {
        guard window.contains(p), await Model.app(at: p) == pid else { return false }
        return !(await covers(p))
    }
    /// The bar of the part that scrolls around this. Goes straight up, and not for long: some apps answer slowly.
    private func bar(around e: AXUIElement?, _ way: Quick.Way) -> AXUIElement? {
        let bar = way.x == 0 ? "AXVerticalScrollBar" : "AXHorizontalScrollBar", from = Date()
        var next = e
        for _ in 0..<40 {
            guard let e = next, Date().timeIntervalSince(from) < 0.15 else { return nil }
            if let b = Screen.element(e, bar) { return b }
            next = Screen.element(e, "AXParent")
        }
        return nil
    }
    private func value(_ bar: AXUIElement?) -> Double? { bar.flatMap { (Screen.attribute($0, "AXValue") as? NSNumber)?.doubleValue } }

    /// The pointer goes back, unless the person has moved it since.
    private func putBack(_ s: Spot) {
        guard let from = s.from, let now = pointer, abs(now.x - s.at.x) < 4, abs(now.y - s.at.y) < 4 else { return }
        Hands.putPointer(at: from)
    }
    private func wheel(_ way: Quick.Way, _ points: Int, at p: CGPoint) {
        // Up and left are positive for a wheel.
        let e = Hands.tagged(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(-way.y * points), wheel2: Int32(-way.x * points), wheel3: 0))
        e?.location = p
        e?.flags = flags
        Hands.post(e)
    }
    private func hasMoved(_ s: Spot, _ was: Double?) -> Bool {
        if let was, let now = value(s.bar) { return abs(now - was) > 0.0005 }
        guard let thing = s.thing else { return false }
        return Screen.frame(thing) != s.frame
    }

    private func scroll(_ way: Quick.Way, _ far: Quick.Far, _ times: Int, _ pid: pid_t) async -> Done? {
        guard let s = await spot(way, pid) else { return nil }
        defer { putBack(s) }
        let was = value(s.bar)
        if let was, way == .up, was <= 0.0005 { return Done(.worked("Already at the top"), pid) }
        if let was, way == .down, was >= 0.9995 { return Done(.worked("Already at the bottom"), pid) }
        // The setting is about a plain "scroll down". "A bit", "a lot" and "two pages" say themselves how far.
        var left = Int(Double(Quick.points(far, shown: s.shown) * times) * (far == .usual ? Preferences.scrollBy.factor : 1))
        while left > 0, !Task.isCancelled {
            await Hold.shared.wait()
            let n = min(left, 120)
            wheel(way, n, at: s.at)
            left -= n
            await pause(8)
        }
        if Task.isCancelled { return Done(.stopped, pid) }
        guard await soon(700, { self.hasMoved(s, was) }) else {
            // Its own bar says this part stayed where it was, so the ordinary way may try the biggest part of the window.
            if was != nil, way.x == 0, far == .usual, times == 1 { return nil }
            return Done(.nothingChanged("I tried to scroll, but nothing moved."), pid)
        }
        let said: Said
        switch way {
        case .up: said = Said("Scrolled up")
        case .down: said = Said("Scrolled down")
        case .left: said = Said("Scrolled left")
        case .right: said = Said("Scrolled right")
        }
        noteScroll(said, s.bar, was, pid)
        return Done(.worked(said), pid)
    }
    private func noteScroll(_ said: Said, _ bar: AXUIElement?, _ was: Double?, _ pid: pid_t) {
        guard let bar, let was else { Journal.small(said, pid: pid); return }
        Journal.small(said, pid: pid) { AXUIElementSetAttributeValue(bar, "AXValue" as CFString, NSNumber(value: was)) == .success }
    }

    private func edge(top: Bool, _ pid: pid_t) async -> Done? {
        guard let s = await spot(top ? .up : .down, pid) else { return nil }
        defer { putBack(s) }
        let was = value(s.bar), goal = top ? 0.0 : 1.0, said = top ? Said("Scrolled to the top") : Said("Scrolled to the bottom")
        if let was, abs(was - goal) < 0.0005 { return Done(top ? .worked("Already at the top") : .worked("Already at the bottom"), pid) }
        if let bar = s.bar, was != nil {
            AXUIElementSetAttributeValue(bar, "AXValue" as CFString, NSNumber(value: goal))
            if await soon(400, { self.hasMoved(s, was) }) { noteScroll(said, bar, was, pid); return Done(.worked(said), pid) }
        }
        Hands.key(top ? "home" : "end", pid: pid)
        guard await soon(700, { self.hasMoved(s, was) }) else { return Done(.nothingChanged("I tried to scroll, but nothing moved."), pid) }
        noteScroll(said, s.bar, was, pid)
        return Done(.worked(said), pid)
    }

    /// Scrolls on by itself. The most is ten minutes.
    private func glide(_ way: Quick.Way, _ speed: Quick.Speed, _ pid: pid_t) async -> Done? {
        guard let s = await spot(way, pid) else { return nil }
        begin(Going(way: way, speed: speed))
        defer { finish(); putBack(s) }
        let until = Date().addingTimeInterval(600), first = value(s.bar)
        var looked = Date(), last = first, lastWay = way
        while let g = current(), !g.over, !Task.isCancelled, Date() < until {
            if Hold.shared.paused { await Hold.shared.wait(); looked = Date(); last = value(s.bar); continue }
            wheel(g.way, max(1, Int(Double(g.speed == .slow ? 2 : g.speed == .fast ? 10 : 4) * Preferences.scrollSpeed.factor)), at: pointer ?? s.at)
            await pause(25)
            guard Date().timeIntervalSince(looked) > 0.9 else { continue }
            // The pointer left the app, or is on its way to the Stop button.
            if let p = pointer { if await Model.app(at: p) != pid { break }; if await covers(p) { break } }
            if way.y != 0, g.way.y != 0, let bar = s.bar, let now = value(bar) {
                if g.way == lastWay, let last, abs(now - last) < 0.00001 { break }      // the end
                last = now
            }
            looked = Date(); lastWay = g.way
        }
        noteScroll(Said("Stopped scrolling"), s.bar, first, pid)
        return Done(.worked("Stopped scrolling"), pid)
    }

    // MARK: tabs

    private func tab(_ t: Quick.Tab, _ times: Int, _ pid: pid_t) async -> Done? {
        guard let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier, let keys = Quick.keys(for: t, in: id).flatMap({ Hands.has($0) ? $0 : Quick.otherKeys(for: t, in: id) }) else { return await byStrip(t, pid) }
        if Policy.isForbidden(keys: keys) { return nil }
        if Agent.mustAsk(keys: keys, pid), !(await confirm(.init(action: "Press \(keys)", app: name(pid), frame: .zero))) { return Done(.failed("Cancelled. Nothing was pressed."), pid) }
        // A window's title is the name of its tab.
        let was = Screen.windowTitle(pid), box = Screen.window(pid)
        for i in 0..<max(1, times) {
            if Task.isCancelled { return Done(.stopped, pid) }
            await Hold.shared.wait()
            if i > 0 { await pause(60) }
            guard Hands.key(keys, pid: pid) else { return nil }
            // An editor keeps its list of tabs open for as long as Control is down.
            if keys == "ctrl+tab" { Hands.controlUp(pid: pid) }
        }
        let changed = await soon(800) { Screen.windowTitle(pid) != was || !self.same(Screen.window(pid), box) }
        // Nothing changes either when that tab is on already, or when there are fewer.
        if !changed, let box, let done = stood(t, TabStrip.tabs(box), pid) { return done }
        guard changed else { return Done(.nothingChanged("I pressed \(keys), but I didn't see anything change."), pid) }
        if let box, ![.new, .close, .reopen].contains(t) { TabStrip.leaves(box, was) }
        Journal.small(Said("Pressed \(keys)"), pid: pid)
        return Done(.worked("Pressed \(keys)"), pid, closed: t == .close && box.map { Screen.attribute($0, "AXRole") == nil } ?? false)
    }
    /// The window stayed as it was: with that tab on already, that is what was asked for.
    private func stood(_ t: Quick.Tab, _ tabs: [TabStrip.Tab], _ pid: pid_t) -> Done? {
        guard isBrowser(pid), let pick = TabStrip.pick(t, names: tabs.map(\.name), on: nil, was: nil) else { return nil }
        switch pick {
        case .none(let of): if case .at(let n) = t { return Done(.failed("There is no tab \(n). This window has \(of)."), pid) }; return nil
        case .tab(let i): return tabs[i].on ? Done(.worked("That tab is open already"), pid) : nil
        }
    }
    private func isBrowser(_ pid: pid_t) -> Bool { NSRunningApplication(processIdentifier: pid)?.bundleIdentifier.map(Quick.isBrowser) ?? false }
    /// By the browser's own row of tabs, for what it has no keys for.
    private func byStrip(_ t: Quick.Tab, _ pid: pid_t) async -> Done? {
        guard isBrowser(pid), let box = Screen.window(pid) else { return nil }
        let tabs = TabStrip.tabs(box), on = tabs.firstIndex(where: \.on), was = Screen.windowTitle(pid)
        guard let pick = TabStrip.pick(t, names: tabs.map(\.name), on: on, was: TabStrip.was(box)) else { return nil }
        guard case .tab(let i) = pick, !tabs[i].on else { return stood(t, tabs, pid) }
        guard await calm(Said("Switch to another tab"), pid) else { return Done(.failed("Cancelled. Nothing was pressed."), pid) }
        guard TabStrip.press(tabs[i]) else { return nil }
        guard await soon(800, { Screen.windowTitle(pid) != was || TabStrip.tabs(box).dropFirst(i).first?.on == true }) else { return Done(.nothingChanged("I pressed the tab, but I didn't see anything change."), pid) }
        TabStrip.leaves(box, was)
        let said = Said("Switched to another tab")
        Journal.small(said, pid: pid) { on.map { TabStrip.press(tabs[$0]) } ?? false }
        return Done(.worked(said), pid)
    }
    private func same(_ a: AXUIElement?, _ b: AXUIElement?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return CFEqual(a, b)
    }

    // MARK: sound

    private func loudness(_ c: MacSound.Change, _ pid: pid_t) async -> Done? { Done(await AppMute.change(c, pid: pid) { await self.calm($0, pid) }, pid) }
    /// nil: the other of the two.
    private func sound(_ on: Bool?, _ said: String, _ pid: pid_t) async -> Done? {
        // In a call "mute" may be about the microphone, and then turning the sound off is wrong. So may "unmute", unless the Mac is silent.
        if !(on == true && MacSound.isOff), !Media.namesTheSound(said), await inACall() { return nil }
        return await loudness(.on(on), pid)
    }
    /// Another app listens to the microphone.
    private func inACall() async -> Bool {
        if let others = Media.othersListen { return others }
        return MacSound.microphoneInUse ? !(await listens()) : false
    }

    // MARK: apps

    private func app(called name: String) -> NSRunningApplication? {
        let all = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != getpid() }
        if Quick.meansTheBrowser(name) { return browser(all) }
        let names: [[String]] = all.map { a in [a.localizedName, a.bundleURL?.deletingPathExtension().lastPathComponent].compactMap { $0 } }
        return Quick.app(called: name, among: names).map { all[$0] }
    }
    /// "The browser" is the one that is open. Of several the only one with a window in view, else nobody can tell.
    private func browser(_ all: [NSRunningApplication]) -> NSRunningApplication? {
        let open = all.filter { $0.bundleIdentifier.map(Quick.isBrowser) ?? false }
        if open.count < 2 { return open.first }
        let shown = Set(Self.windows().map(\.pid)), seen = open.filter { shown.contains($0.processIdentifier) }
        return seen.count == 1 ? seen[0] : nil
    }
    /// The ordinary windows of all apps, the one in front first. `all`: also those that are put away or on another desktop.
    private static func windows(all: Bool = false) -> [(id: CGWindowID, pid: pid_t, frame: CGRect, title: String)] {
        let what: CGWindowListOption = all ? [.optionAll, .excludeDesktopElements] : [.optionOnScreenOnly, .excludeDesktopElements]
        return ((CGWindowListCopyWindowInfo(what, kCGNullWindowID) as? [[String: Any]]) ?? []).compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0, let id = w[kCGWindowNumber as String] as? CGWindowID, let p = w[kCGWindowOwnerPID as String] as? pid_t, p != getpid(),
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b), f.width > 60, f.height > 60 else { return nil }
            return (id, p, f, w[kCGWindowName as String] as? String ?? "")
        }
    }
    private func isFront(_ pid: pid_t) -> Bool { Behind.isFront(pid) }

    /// Brings an open app to the front. It may be on a website LordMouse stays out of: going there does nothing on it.
    private func front(_ a: NSRunningApplication, from: pid_t) async -> Done? {
        let pid = a.processIdentifier, called = a.localizedName ?? "", target = a.bundleURL.map { Finder_.Target.app($0) }
        if let target, let no = Policy.refusal(target) { return Done(.failed(no), from) }
        if Behind.on { return nil }      // opened the ordinary way, which leaves it behind
        guard await calm(Said("Switch to \(called)"), from) else { return Done(.failed("Cancelled. Nothing was done."), from) }
        let windows = (Screen.attribute(Screen.application(pid), "AXWindows") as? [AXUIElement]) ?? []
        if a.isHidden { _ = a.unhide() }
        if !windows.isEmpty, windows.allSatisfy({ isSet($0, "AXMinimized") }) { set(windows[0], "AXMinimized", false) }
        // Without a window, opening it once more gives it one, as a click in the Dock does.
        if !windows.isEmpty || Screen.blocked(pid) || target == nil {
            _ = a.activate()
            if !(await soon(700, { self.isFront(pid) })) { set(Screen.application(pid), "AXFrontmost", true) }
        }
        if !(await soon(windows.isEmpty ? 100 : 500, { self.isFront(pid) })) || windows.isEmpty {
            guard let target else { return nil }
            let (o, p) = await Finder_.open(target)
            guard o.ok else { return Done(o, p ?? pid) }
        }
        let said = Said("Opened \(called)")
        Journal.small(said, pid: pid) { NSRunningApplication(processIdentifier: from)?.activate() ?? false }
        return Done(.worked(said), pid)
    }
    /// The app whose window is right behind this one's.
    private func back(_ pid: pid_t) async -> Done? {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        for w in list where (w[kCGWindowLayer as String] as? Int) == 0 {
            guard let p = w[kCGWindowOwnerPID as String] as? pid_t, p != pid, p != getpid(), let a = NSRunningApplication(processIdentifier: p), a.activationPolicy == .regular else { continue }
            return await front(a, from: pid)
        }
        return nil
    }

    /// The window right behind this one, also of the same app. With nothing else in view, one that was put away.
    private func backWindow(_ pid: pid_t) async -> Done? {
        let mine = Screen.window(pid), here = mine.map(Screen.frame)
        // Small windows like a palette lie over the one in use, so that one is found by its place.
        var list = Self.windows()
        guard let at = list.firstIndex(where: { w in w.pid == pid && here.map { h in Self.close(h, w.frame) } ?? true }) else { return await back(pid) }
        list.removeSubrange(...at)
        for w in list {
            if w.pid != pid {
                guard let a = NSRunningApplication(processIdentifier: w.pid), a.activationPolicy == .regular else { continue }
                return await front(a, from: pid)
            }
            let own = ((Screen.attribute(Screen.application(pid), "AXWindows") as? [AXUIElement]) ?? []).filter { e in !(mine.map { CFEqual($0, e) } ?? false) && !isSet(e, "AXMinimized") && Screen.attribute(e, "AXSubrole") as? String == "AXStandardWindow" }
            let fits = own.filter { Self.close(Screen.frame($0), w.frame) }
            // Two in the same place: by the name, which macOS only gives with permission to see the screen.
            guard let win = fits.first(where: { !w.title.isEmpty && Screen.attribute($0, "AXTitle") as? String == w.title }) ?? fits.first else { continue }
            return await raise(win, over: mine, pid)
        }
        let away = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != getpid() }.sorted { a, _ in a.processIdentifier == pid }
        for a in away where !Screen.blocked(a.processIdentifier) {
            let all = (Screen.attribute(Screen.application(a.processIdentifier), "AXWindows") as? [AXUIElement]) ?? []
            guard let win = all.first(where: { isSet($0, "AXMinimized") }) else { continue }
            if a.processIdentifier == pid { return await raise(win, over: mine, pid) }
            if all.allSatisfy({ isSet($0, "AXMinimized") }) { return await front(a, from: pid) }
        }
        return nil
    }
    private func raise(_ win: AXUIElement, over mine: AXUIElement?, _ pid: pid_t) async -> Done? {
        if let no = refused(pid) { return no }
        guard await calm(Said("Switch to another window"), pid) else { return Done(.failed("Cancelled. Nothing was done."), pid) }
        if isSet(win, "AXMinimized") { set(win, "AXMinimized", false) }
        set(win, "AXMain", true)
        guard AXUIElementPerformAction(win, "AXRaise" as CFString) == .success else { return nil }
        guard await soon(700, { self.same(Screen.window(pid), win) }) else { return Done(.nothingChanged("The window didn’t change."), pid) }
        let said = Said("Switched to another window")
        Journal.small(said, pid: pid) { mine.map { AXUIElementPerformAction($0, "AXRaise" as CFString) == .success } ?? false }
        return Done(.worked(said), pid)
    }

    /// The ordinary Quit, as in the app's own menu: it can still ask to save. LordMouse never forces an app to quit.
    private func quit(_ pid: pid_t) async -> Done? {
        guard let a = NSRunningApplication(processIdentifier: pid), pid != getpid() else { return nil }
        let called = name(pid)
        if a.bundleIdentifier == "com.apple.finder" { return Done(.failed("The Finder always stays open."), pid) }
        // Quitting asks, as its keys do.
        guard Policy.goesAhead ? true : await confirm(.init(action: "Quit \(called)", app: called, frame: Screen.window(pid).map(Screen.frame) ?? .zero)) else { return Done(.failed("Cancelled. Nothing was done."), pid) }
        guard a.terminate(), await soon(1500, { a.isTerminated }) else { return Done(.nothingChanged("\(called) is still open. It may be asking you something."), pid) }
        Journal.small(Said("Quit \(called)"), pid: pid)
        return Done(.worked("Quit \(called)"), pid, closed: true)
    }

    // MARK: windows

    /// What was done to a window here, for "restore". No frame: it was put away.
    private struct Changed { let window: AXUIElement, pid: pid_t, was: CGRect?, now: CGRect? }
    private var changed: [Changed] = []
    private func remember(_ c: Changed) { locked { changed.append(c); if changed.count > 20 { changed.removeFirst() } } }

    private func isSet(_ e: AXUIElement, _ what: String) -> Bool { (Screen.attribute(e, what) as? NSNumber)?.boolValue == true }
    @discardableResult
    private func set(_ e: AXUIElement, _ what: String, _ on: Bool) -> Bool {
        AXUIElementSetAttributeValue(e, what as CFString, on ? kCFBooleanTrue : kCFBooleanFalse) == .success
    }
    private func press(_ win: AXUIElement, _ button: String) -> Bool {
        guard let b = Screen.element(win, button) else { return false }
        let r = AXUIElementPerformAction(b, "AXPress" as CFString)
        return r == .success || r == .cannotComplete      // an app that asks something first answers late
    }

    private func window(_ what: Quick.Do, _ pid: pid_t) async -> Done? {
        if what == .restore { return await restore(pid) }
        if what == .quit { return await quit(pid) }
        guard let win = Screen.window(pid) else { return Done(.failed("That app has no open window."), pid) }
        let was = Screen.frame(win), whole = isSet(win, "AXFullScreen")
        switch what {
        case .restore, .quit: return nil
        case .close:
            // Closing a window asks, as ⌘W does.
            let title = Screen.windowTitle(pid)
            guard Policy.goesAhead ? true : await confirm(.init(action: "Close the window", app: name(pid), frame: was, detail: title.isEmpty ? nil : title)) else { return Done(.failed("Cancelled. Nothing was pressed."), pid) }
            guard press(win, "AXCloseButton") else { return nil }
            let gone = await soon(1200) { Screen.attribute(win, "AXRole") == nil }
            return Done(gone ? .worked("Closed the window") : .nothingChanged("The window is still open. The app may be asking you something."), pid, closed: gone)
        case .minimize:
            guard await calm(Said("Minimize the window"), pid) else { return Done(.failed("Cancelled. Nothing was done."), pid) }
            guard set(win, "AXMinimized", true) || press(win, "AXMinimizeButton") else { return nil }
            guard await soon(1000, { self.isSet(win, "AXMinimized") }) else { return Done(.nothingChanged("The window didn’t change."), pid) }
            remember(Changed(window: win, pid: pid, was: nil, now: nil))
            let said = Said("Minimized the window")
            Journal.small(said, pid: pid) { AXUIElementSetAttributeValue(win, "AXMinimized" as CFString, kCFBooleanFalse) == .success }
            return Done(.worked(said), pid)
        case .maximize:
            if whole { return Done(.worked("The window already fills the screen"), pid) }
            guard await calm(Said("Make the window fill the screen"), pid) else { return Done(.failed("Cancelled. Nothing was done."), pid) }
            let screens = await Self.screens()
            guard let s = screens.max(by: { Self.shared($0, was) < Self.shared($1, was) }) else { return nil }
            if Self.close(was, s) { return Done(.worked("The window already fills the screen"), pid) }
            guard isSettable(win, "AXSize") else {
                guard press(win, "AXZoomButton") else { return nil }
                return await moved(win, was, pid, Said("The window fills the screen"))
            }
            await place(win, s)
            return await moved(win, was, pid, Said("The window fills the screen"))
        case .move(let to):
            // Out of full screen first, which only the person should decide.
            if whole { return nil }
            guard isSettable(win, "AXPosition") else { return nil }
            let screens = await Self.screens()
            guard let goal = Quick.frame(to, of: was, on: screens, sizes: isSettable(win, "AXSize")) else {
                return to == .otherScreen ? Done(.failed("There is only one screen."), pid) : nil
            }
            guard await calm(Said("Move the window"), pid) else { return Done(.failed("Cancelled. Nothing was done."), pid) }
            if Self.close(was, goal) { return Done(.worked("The window is already there"), pid) }
            await place(win, goal)
            // It didn't become that small: at least its edge is where the screen ends.
            let now = Screen.frame(win)
            if abs(now.width - goal.width) > 4 || abs(now.height - goal.height) > 4, to != .otherScreen, let fits = Quick.frame(to, of: now, on: screens, sizes: false) { put(win, fits.origin) }
            return await moved(win, was, pid, Said("Moved the window"))
        }
    }
    private func moved(_ win: AXUIElement, _ was: CGRect, _ pid: pid_t, _ said: Said) async -> Done {
        guard await soon(700, { !Self.close(Screen.frame(win), was) }) else { return Done(.nothingChanged("The window didn’t change."), pid) }
        remember(Changed(window: win, pid: pid, was: was, now: Screen.frame(win)))
        Journal.small(said, pid: pid) { await self.place(win, was); return Self.close(Screen.frame(win), was) }
        return Done(.worked(said), pid)
    }
    /// The last thing that was done to a window of this app, if the window is still as it was left.
    private func restore(_ pid: pid_t) async -> Done? {
        let mine = locked { changed.filter { $0.pid == pid } }
        let last = mine.last { c in c.now.map { !isSet(c.window, "AXMinimized") && Self.close(Screen.frame(c.window), $0) } ?? isSet(c.window, "AXMinimized") }
        var win = last?.window
        if win == nil {
            if let w = Screen.window(pid), isSet(w, "AXFullScreen") { win = w }
            else { win = (Screen.attribute(Screen.application(pid), "AXWindows") as? [AXUIElement])?.first { isSet($0, "AXMinimized") } }
        }
        // Nothing to go back to, so "restore" is about something in the app.
        guard let win else { return nil }
        guard await calm(Said("Restore the window"), pid) else { return Done(.failed("Cancelled. Nothing was done."), pid) }
        let said = Said("Restored the window")
        if let was = last?.was {
            await place(win, was)
            locked { changed.removeAll { CFEqual($0.window, win) } }
            guard await soon(700, { Self.close(Screen.frame(win), was) }) else { return Done(.nothingChanged("The window didn’t change."), pid) }
        } else {
            let what = isSet(win, "AXMinimized") ? "AXMinimized" : "AXFullScreen"
            guard set(win, what, false), await soon(1500, { !self.isSet(win, what) }) else { return Done(.nothingChanged("The window didn’t change."), pid) }
            locked { changed.removeAll { CFEqual($0.window, win) && $0.now == nil } }
            if !isFront(pid), !Behind.on { _ = NSRunningApplication(processIdentifier: pid)?.activate() }
        }
        Journal.small(said, pid: pid)
        return Done(.worked(said), pid)
    }

    private func isSettable(_ e: AXUIElement, _ what: String) -> Bool {
        var yes = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(e, what as CFString, &yes) == .success && yes.boolValue
    }
    private func put(_ win: AXUIElement, _ at: CGPoint) {
        var p = at
        if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(win, "AXPosition" as CFString, v) }
    }
    private func size(_ win: AXUIElement, _ to: CGSize) {
        var s = to
        if let v = AXValueCreate(.cgSize, &s) { AXUIElementSetAttributeValue(win, "AXSize" as CFString, v) }
    }
    /// Size, place and size again: macOS keeps a window from being bigger than the screen it is still on. Some apps glide there, so it looks once more.
    private func place(_ win: AXUIElement, _ f: CGRect) async {
        let sizes = isSettable(win, "AXSize")
        for _ in 0..<2 {
            if sizes { size(win, f.size) }
            put(win, f.origin)
            if sizes { size(win, f.size) }
            if await soon(300, { Self.close(Screen.frame(win), f) }) { return }
        }
    }
    private static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 8 && abs(a.minY - b.minY) < 8 && abs(a.width - b.width) < 8 && abs(a.height - b.height) < 8
    }
    private static func shared(_ a: CGRect, _ b: CGRect) -> CGFloat { let r = a.intersection(b); return r.isNull ? 0 : r.width * r.height }
    /// The part of each screen that windows can use, without the menu bar and the Dock, measured from the top left.
    @MainActor private static func screens() -> [CGRect] {
        guard let main = NSScreen.screens.first else { return [] }
        return NSScreen.screens.map { s in
            let v = s.visibleFrame
            return CGRect(x: v.minX, y: main.frame.height - v.maxY, width: v.width, height: v.height)
        }
    }

    // MARK: the pointer

    private var pointer: CGPoint? { CGEvent(source: nil)?.location }

    private func mouse(_ type: CGEventType, _ p: CGPoint, _ button: CGMouseButton = .left, count: Int? = nil) {
        let e = Hands.tagged(CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type, mouseCursorPosition: p, mouseButton: button))
        if let count { e?.setIntegerValueField(.mouseEventClickState, value: Int64(count)) }
        e?.flags = flags      // a click while Shift is held is a click with Shift
        Hands.post(e)
    }

    /// What is at a point, and the app it belongs to.
    private func thing(at p: CGPoint, else pid: pid_t) async -> (Control?, pid_t) {
        var c = Screen.control(at: p)
        let there = await Model.app(at: p), owner = c?.ref.flatMap(Screen.owner) ?? there ?? pid
        // An icon has no name, but the button it sits in has.
        if let ref = c?.ref, c?.label.isEmpty == true, let around = Screen.namedAncestor(of: ref) { c = around }
        return (c, owner)
    }
    private func called(_ c: Control?) -> Said { c.flatMap { $0.leaf.isEmpty ? nil : Said(verbatim: String($0.leaf.prefix(80))) } ?? Said("what is under the pointer") }
    /// The same for the result, which History keeps. The person only pointed there, so what a private window calls it isn't written down.
    private func noted(_ c: Control?, _ pid: pid_t) -> Said { called(PrivateWindows.hides(c?.ref, pid: pid) ? nil : c) }

    private func click(_ button: Quick.Button, _ count: Int, _ pid: pid_t) async -> Done? {
        guard let p = pointer else { return nil }
        if await covers(p) { return Done(.failed("The pointer is on LordMouse’s own window. Point at something in an app first."), pid) }
        let (c, of) = await thing(at: p, else: pid)
        if let no = refused(of) { return no }
        if Screen.blocked(of) { return nil }
        if let c, let no = Policy.forbidden(c) { return Done(.failed(no), of) }
        let what = called(c), noted = self.noted(c, of)      // before the click: it may close the window
        var risk = c.flatMap { Risk.reason($0, request: "click", written: Agent.cursorHasWords(of)) }
        // The right button only opens a menu. The middle one closes a tab.
        if button == .right { risk = nil }
        if button == .middle, let c, ["Tab", "RadioButton"].contains(c.role) { risk = "close window" }
        if Policy.mustAsk(risk) {
            let q = button == .right ? Engine.Question(action: "Right-click \(what.words)", app: name(of), frame: c?.frame ?? .zero, risky: false)
                : count == 2 ? Engine.Question(action: "Double-click \(what.words)", app: name(of), frame: c?.frame ?? .zero, risky: risk != nil)
                : Engine.Question(action: "Click \(what.words)", app: name(of), frame: c?.frame ?? .zero, risky: risk != nil)
            guard await confirm(q) else { return Done(.failed("Cancelled. Nothing was clicked."), of) }
            // The person moved the pointer to say yes, and the app may have moved on too.
            await pause(120)
            let (now, still) = await thing(at: p, else: pid)
            guard still == of, now?.label == c?.label, !(await covers(p)) else { return Done(.failed("Something else is there now, so I didn’t click."), of) }
        }
        await Hold.shared.wait()
        if Task.isCancelled { return Done(.stopped, of) }
        mouse(.mouseMoved, p)
        await pause(15)
        let types: (CGEventType, CGEventType, CGMouseButton) = switch button {
        case .left: (.leftMouseDown, .leftMouseUp, .left)
        case .right: (.rightMouseDown, .rightMouseUp, .right)
        case .middle: (.otherMouseDown, .otherMouseUp, .center)
        }
        for n in 1...max(1, min(count, 3)) {
            mouse(types.0, p, types.2, count: n)
            await pause(30)
            mouse(types.1, p, types.2, count: n)
            await pause(15)
        }
        let said = button == .right ? Said("Right-clicked \(noted.words)") : count == 2 ? Said("Double-clicked \(noted.words)") : Said("Clicked \(noted.words)")
        Journal.small(said, pid: of)
        return Done(.worked(said), of)
    }

    private static func displays() -> [CGRect] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &n) == .success else { return [] }
        return ids.prefix(Int(n)).map(CGDisplayBounds)
    }
    /// The nearest point that is on a screen.
    private func onScreen(_ p: CGPoint, from: CGPoint) -> CGPoint {
        let all = Self.displays()
        if all.contains(where: { $0.contains(p) }) { return p }
        guard let d = all.first(where: { $0.contains(from) }) else { return from }
        return CGPoint(x: min(max(p.x, d.minX + 1), d.maxX - 2), y: min(max(p.y, d.minY + 1), d.maxY - 2))
    }
    private func off(_ p: CGPoint, _ way: Quick.Way, _ by: Int) -> CGPoint {
        onScreen(CGPoint(x: p.x + CGFloat(way.x * by), y: p.y + CGFloat(way.y * by)), from: p)
    }
    private func go(to p: CGPoint, _ pid: pid_t) async -> Done? {
        guard await calm(Said("Move the pointer"), pid) else { return Done(.failed("Cancelled. Nothing was done."), pid) }
        mouse(locked { down.contains("mouse") } ? .leftMouseDragged : .mouseMoved, p)
        return Done(.worked("Moved the pointer"), pid)
    }
    private func point(_ way: Quick.Way, _ by: Int, _ pid: pid_t) async -> Done? {
        guard let p = pointer else { return nil }
        return await go(to: off(p, way, by), pid)
    }
    /// On the screen the pointer is on. Not quite in the corner: something may start there.
    private func point(at place: Quick.Place, _ pid: pid_t) async -> Done? {
        guard let p = pointer, let d = Self.displays().first(where: { $0.contains(p) }) else { return nil }
        let a = d.insetBy(dx: 24, dy: 24)
        let to: CGPoint
        switch place {
        case .left: to = CGPoint(x: a.minX, y: p.y)
        case .right: to = CGPoint(x: a.maxX, y: p.y)
        case .top: to = CGPoint(x: p.x, y: a.minY)
        case .bottom: to = CGPoint(x: p.x, y: a.maxY)
        case .middle: to = CGPoint(x: a.midX, y: a.midY)
        case .topLeft: to = CGPoint(x: a.minX, y: a.minY)
        case .topRight: to = CGPoint(x: a.maxX, y: a.minY)
        case .bottomLeft: to = CGPoint(x: a.minX, y: a.maxY)
        case .bottomRight: to = CGPoint(x: a.maxX, y: a.maxY)
        case .otherScreen: return nil
        }
        return await go(to: to, pid)
    }

    private func drag(_ way: Quick.Way, _ by: Int, _ pid: pid_t) async -> Done? {
        guard let a = pointer else { return nil }
        let b = off(a, way, by)
        for p in [a, b] { if await covers(p) { return Done(.failed("The pointer is on LordMouse’s own window. Point at something in an app first."), pid) } }
        let (c, of) = await thing(at: a, else: pid), (onto, there) = await thing(at: b, else: pid)
        if let no = refused(of) ?? refused(there) { return no }
        if Screen.blocked(of) || Screen.blocked(there) { return nil }
        // Letting go on the Trash deletes it.
        let risk = onto.flatMap { Risk.reason($0, request: "drag") ?? (Language.norm($0.leaf) == "trash" ? "trash" : nil) }, what = called(c), noted = self.noted(c, of)
        if Policy.mustAsk(risk) {
            guard await confirm(.init(action: "Drag \(what.words) onto \(called(onto).words)", app: name(there), frame: onto?.frame ?? .zero, risky: risk != nil)) else { return Done(.failed("Cancelled. Nothing was done."), of) }
            await pause(120)
            guard await thing(at: a, else: pid).0?.label == c?.label, await thing(at: b, else: pid).0?.label == onto?.label else { return Done(.failed("Something else is there now, so I didn’t drag it."), of) }
        }
        await Hold.shared.wait()
        if Task.isCancelled { return Done(.stopped, of) }
        mouse(.mouseMoved, a)
        await pause(30)
        press(["mouse"], at: a)
        var at = a
        defer { letGo() }
        await pause(120)
        for i in 1...12 where !Task.isCancelled {
            let t = CGFloat(i) / 12
            at = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            mouse(.leftMouseDragged, at)
            await pause(20)
        }
        await pause(60)
        if Task.isCancelled { return Done(.stopped, of) }
        Journal.small(Said("Dragged \(noted.words)"), pid: of)
        return Done(.worked("Dragged \(noted.words)"), of)
    }

    // MARK: held keys

    private static let codes: [String: CGKeyCode] = ["shift": 56, "ctrl": 59, "alt": 58, "space": 49, "left": 123, "right": 124, "down": 125, "up": 126, "w": 13, "a": 0, "s": 1, "d": 2]
    private static let masks: [String: CGEventFlags] = ["shift": .maskShift, "ctrl": .maskControl, "alt": .maskAlternate]
    /// The modifiers that are held now.
    private var flags: CGEventFlags { locked { heldFlags() } }
    /// Only inside `locked`.
    private func heldFlags() -> CGEventFlags {
        var f: CGEventFlags = []
        for k in down { if let m = Self.masks[k] { f.insert(m) } }
        return f
    }
    /// Only inside `locked`, so that no key goes down after everything was let go.
    private func send(_ k: String, down isDown: Bool, at p: CGPoint = .zero, again: Bool = false) {
        let src = CGEventSource(stateID: .hidSystemState), e: CGEvent?
        if k == "mouse" {
            e = CGEvent(mouseEventSource: src, mouseType: isDown ? .leftMouseDown : .leftMouseUp, mouseCursorPosition: p, mouseButton: .left)
            e?.setIntegerValueField(.mouseEventClickState, value: 1)
        } else {
            guard let code = Self.codes[k] else { return }
            e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: isDown)
            if again { e?.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
        }
        e?.flags = heldFlags()
        Hands.post(Hands.tagged(e))
    }
    private func press(_ keys: [String], at p: CGPoint) {
        locked {
            if going?.over == true { return }      // stopped before it began
            for k in keys { down.append(k); send(k, down: true, at: p) }
        }
    }
    private func again(_ k: String) { locked { if down.contains(k) { send(k, down: true, again: true) } } }
    /// Lets go of everything that is held, the last one first.
    func letGo() {
        let p = pointer ?? .zero
        locked { while let k = down.popLast() { send(k, down: false, at: p) } }
    }

    /// The window of an app that has the keys, and how many boxes hang on it.
    private final class Place {
        let pid: pid_t
        private var window: AXUIElement?, boxes = 0
        /// How often each of its windows was looked at since. Those that were there from the start are done with.
        private var looked: [CGWindowID: Int] = [:]
        /// The app gave no answer when it was last asked.
        private(set) var busy = false
        /// The key goes up then.
        var until = Date.distantFuture
        /// One that is slow gets more time, or a box that opens in it would go unnoticed: it might never answer within a second.
        private var wait: Double { busy ? min(3, max(0.1, until.timeIntervalSinceNow)) : 1 }
        /// Before the key goes down, so that what it brings up isn't taken for how it was. An app that is slow is asked twice. Some, like games,
        /// never answer: then the key is held without looking.
        init(_ pid: pid_t) {
            self.pid = pid
            for _ in 0..<2 {
                let now = Screen.windowNow(pid, wait: wait); busy = now.busy
                if busy { continue }
                window = now.window; boxes = Self.boxes(window); looked = Screen.shown(pid).mapValues { _ in Self.looks }; break
            }
            busy = false
        }
        /// It still is that one. True as well when the app never told which one it was, and while it is too busy to answer: that says nothing about another window.
        var stands: Bool {
            guard let window else { return true }
            let now = Screen.windowNow(pid, wait: wait); busy = now.busy
            if busy { return true }
            guard let now = now.window else { return false }
            return CFEqual(window, now) && Self.boxes(now) == boxes && !hasPopover
        }
        /// A popover that hangs on a button came up. Only a window that is new is asked about, a few times, as it may not know what is in it at first.
        private var hasPopover: Bool {
            for (id, f) in Screen.shown(pid) where looked[id, default: 0] < Self.looks {
                looked[id, default: 0] += 1
                if Screen.inBox(CGPoint(x: f.midX, y: f.midY), pid) { looked[id] = 0; return true }
            }
            return false
        }
        private static let looks = 10
        private static func boxes(_ w: AXUIElement?) -> Int { w.map(Screen.boxes) ?? 0 }
    }

    #if DEBUG
    /// For the app's own checks: whether a key that is held from now on may stay down. Presses nothing.
    static func watch(_ pid: pid_t) -> () -> Bool { let p = Place(pid); return { p.stands } }
    #endif

    /// Holds keys or the mouse button for as long as was said, at most a minute, and twenty seconds if nothing was said.
    private func hold(_ keys: [String], _ seconds: Int?, _ pid: pid_t) async -> Done? {
        let named = keys == ["mouse"] ? Said("the mouse button") : Said(verbatim: keys.map { $0 == "alt" ? "option" : $0 == "ctrl" ? "control" : $0 }.joined(separator: " + "))
        let types = keys.filter { $0 != "mouse" && Self.masks[$0] == nil }
        var p = pointer ?? .zero, of = pid
        if keys == ["mouse"] {
            guard let here = pointer else { return nil }
            p = here
            if await covers(p) { return Done(.failed("The pointer is on LordMouse’s own window. Point at something in an app first."), pid) }
            // Letting go is a click, so the rules are those of a click.
            let (c, owner) = await thing(at: p, else: pid)
            of = owner
            if let no = refused(of) { return no }
            if Screen.blocked(of) { return nil }
            if let c, let no = Policy.forbidden(c) { return Done(.failed(no), of) }
            let risk = c.flatMap { Risk.reason($0, request: "click", written: Agent.cursorHasWords(of)) }
            if Policy.mustAsk(risk) {
                guard await confirm(.init(action: "Click \(called(c).words)", app: name(of), frame: c?.frame ?? .zero, risky: risk != nil)) else { return Done(.failed("Cancelled. Nothing was clicked."), of) }
                await pause(120)
                guard await thing(at: p, else: pid).0?.label == c?.label, !(await covers(p)) else { return Done(.failed("Something else is there now, so I didn’t click."), of) }
            }
        } else {
            if !types.isEmpty, Policy.secureInput || Agent.cursorInPassword(pid) { return Done(.failed("That's a password field. Please type it yourself."), pid) }
            let with = keys.filter { Self.masks[$0] != nil }
            // Again and again Control+W would close one tab after the other.
            if !types.isEmpty, with.contains(where: { $0 != "shift" }) { return nil }
            let combos = types.map { (with + [$0]).joined(separator: "+") }
            if combos.contains(where: Policy.isForbidden) { return nil }
            let asks = combos.isEmpty ? Policy.mustAsk(nil) : combos.contains { Agent.mustAsk(keys: $0, pid) }
            if asks, !(await confirm(.init(action: "Hold \(named.words)", app: name(pid), frame: .zero, risky: !Policy.mustAsk(nil)))) { return Done(.failed("Cancelled. Nothing was pressed."), pid) }
            // The keys go to the app in front.
            if !isFront(pid) {
                _ = NSRunningApplication(processIdentifier: pid)?.activate()
                guard await soon(700, { self.isFront(pid) }) else { return nil }
            }
        }
        if Task.isCancelled { return Done(.stopped, of) }
        // From here on "let go" is about this, also while a slow app is still being asked.
        begin(Going(holds: keys))
        defer { finish(); onHold([]) }
        // Where a key goes down that comes again and again. In a box that the app opens after that it would choose something, like "Save".
        let place = types.isEmpty ? nil : Place(pid)
        // That took a few seconds in an app that is slow.
        if place != nil {
            if Task.isCancelled { return Done(.stopped, of) }
            if current()?.over == true { return Done(.worked("Let go of \(named.words)"), of) }
            if Policy.secureInput || Agent.cursorInPassword(pid) { return Done(.failed("That's a password field. Please type it yourself."), pid) }
            if !isFront(pid), !(await soon(100, { self.isFront(pid) })) { return nil }
        }
        onHold(keys)
        press(keys, at: p)
        let long = min(max(seconds ?? 20, 1), 60), until = Date().addingTimeInterval(Double(long))
        place?.until = until
        // A question to a slow app can take many seconds. The key goes up in time all the same.
        let onTime = Task.detached { [self] in try? await Task.sleep(for: .seconds(until.timeIntervalSinceNow)); if !Task.isCancelled { letGo() } }
        defer { onTime.cancel() }
        var next = Date().addingTimeInterval(0.4), looked = Date()
        while let g = current(), !g.over, !Task.isCancelled, Date() < until {
            await pause(33)
            // Another app: these keys were not meant for that. As the front changes hands there is a moment in which no app has it.
            if keys != ["mouse"], !isFront(pid), !(await soon(100, { self.isFront(pid) })) { break }
            guard !types.isEmpty else { continue }
            // Nor for a password field, or a box that has come up since. A busy app may not answer at once, so it is asked again before that counts.
            if Policy.secureInput { break }
            if let place {
                if !place.stands, !(await soon(120, { place.stands && !place.busy })) { break }
                // Until it answers again nothing more is sent: it would all arrive at once, perhaps in a box that has opened by then.
                if place.busy { continue }
            }
            if Date().timeIntervalSince(looked) > 0.5 { looked = Date(); if Agent.cursorInPassword(pid) { break } }
            if Date() >= next, let last = types.last { next = Date().addingTimeInterval(0.033); again(last) }
        }
        return Done(.worked("Let go of \(named.words)"), of)
    }
}
