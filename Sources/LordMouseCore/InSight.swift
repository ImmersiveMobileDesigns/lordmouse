import AppKit
import ApplicationServices

/// Whether the person can see an app that is said to be open. It can run with its windows in the Dock, on another desktop or behind
/// everything else, and then "It's open" isn't so for them.
struct InSight {
    enum Now: Equatable { case seen, minimized, behind, noWindow, notRunning, unknown }

    /// Tests put their own here.
    var now: (_ pid: pid_t) -> Now = InSight.of
    var bring: (_ pid: pid_t) async -> Void = InSight.bringUp
    var front: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    var running: (_ app: URL) -> pid_t? = { url in NSWorkspace.shared.runningApplications.first { $0.bundleURL?.standardizedFileURL == url.standardizedFileURL }?.processIdentifier }
    /// Seconds until a window that was brought up must be there.
    var patience = 2.0

    static func of(_ pid: pid_t) -> Now {
        guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else { return pid > 0 ? .notRunning : .unknown }
        // A tool in the menu bar has no window to see.
        guard app.activationPolicy == .regular, AXIsProcessTrusted(), !Screen.blocked(pid) else { return .unknown }
        let all = Drawing.windows()
        if all.contains(where: { $0.pid == pid && $0.layer == 0 }) { return seen(pid, all) ? .seen : .behind }
        guard let ws = Screen.attribute(Screen.application(pid), "AXWindows") as? [AXUIElement] else { return .unknown }
        if ws.isEmpty { return app.isHidden ? .behind : .noWindow }
        return ws.allSatisfy { Screen.attribute($0, "AXMinimized") as? Bool == true } ? .minimized : .behind
    }
    /// Whether a fair part of one of its windows has nothing over it. `all`: what is on screen, the front one first.
    static func seen(_ pid: pid_t, _ all: [Drawing.Window]) -> Bool {
        for (i, w) in all.enumerated() where w.pid == pid && w.layer == 0 && w.alpha > 0.05 && w.frame.width > 40 && w.frame.height > 40 {
            // LordMouse's own bar and marks float over everything, and so do the clear layers of some tools.
            let over = all[..<i].filter { $0.layer == 0 && $0.alpha > 0.05 && $0.pid != pid }.map(\.frame), n = 8
            var free = 0
            for x in 0..<n { for y in 0..<n {
                let p = CGPoint(x: w.frame.minX + w.frame.width * (Double(x) + 0.5) / Double(n), y: w.frame.minY + w.frame.height * (Double(y) + 0.5) / Double(n))
                if !over.contains(where: { $0.contains(p) }) { free += 1 }
            } }
            if free * 5 >= n * n { return true }
        }
        return false
    }
    /// Takes its window out of the Dock, or makes one, and brings it to the front.
    static func bringUp(_ pid: pid_t) async {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        let ws = (Screen.attribute(Screen.application(pid), "AXWindows") as? [AXUIElement]) ?? []
        if app.isHidden { app.unhide() }
        if let w = ws.first, ws.allSatisfy({ Screen.attribute($0, "AXMinimized") as? Bool == true }) { AXUIElementSetAttributeValue(w, "AXMinimized" as CFString, kCFBooleanFalse) }
        // Opening an app that runs already is what a click in the Dock does: it makes a window if there is none.
        if ws.isEmpty, let url = app.bundleURL { _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: .init()) } else { app.activate() }
    }
    static func notInSight(_ name: String) -> Outcome { .nothingChanged(Said("\(name) is running, but its window isn’t on your screen. Click its icon in the Dock to see it.")) }
}

extension Language {
    /// What a request asks to have opened, one for each such step.
    static func toOpen(_ request: String) -> [String] { steps(request).compactMap { if case .open(let what)? = instant($0) { what } else { nil } } }
}

extension Agent {
    /// The app a request to open something is about that the person can't see, after it was brought up if it can be. The app itself if it
    /// was named, else the one the task ended in: a website, a file.
    private func unseen(_ wanted: [String], _ pid: pid_t) async -> (pid: pid_t, now: InSight.Now)? {
        // A task behind the person's other windows leaves it there: that is what they asked for.
        guard let last = wanted.last, !Behind.on else { return nil }
        var p = pid
        switch Finder_.resolve(last, apps: apps) {
        case .app(let url): guard let there = sight.running(url) else { return (0, .notRunning) }; p = there
        case .own: return nil
        default: break
        }
        var now = sight.now(p)
        // They went on to something else meanwhile: then it stays where it is. So does one that is off limits.
        if let f = sight.front(), ![began, pid, p, getpid()].contains(f) { return nil }
        guard [.minimized, .behind, .noWindow].contains(now), offLimits(p) == nil else { return nil }
        await sight.bring(p)
        let end = Date().addingTimeInterval(sight.patience)
        repeat { try? await Task.sleep(for: .milliseconds(100)); now = sight.now(p) } while now != .seen && Date() < end && !Task.isCancelled
        return now == .seen || now == .unknown || Task.isCancelled ? nil : (p, now)
    }
    /// Asked to open something, it is ending as if that were done, and it isn't so. Said once.
    func notOpen(_ pid: pid_t) async -> String? {
        let wanted = Language.toOpen(asked)
        guard !unseenTold, !dryRun, !wanted.isEmpty, let (p, now) = await unseen(wanted, pid) else { return nil }
        let why: String
        if now == .notRunning {
            // What it opened may have been a window that is gone by now, or another app's: it was done, so it is believed.
            if acted { return nil }
            why = "The user asked for something to be opened, and it isn't running. What was open earlier may have been closed since: go by the look, not by <earlier> or your own messages. Open it now."
        } else {
            let app = Self.inEnglish(p)
            why = "\(app) is running, but its window is \(now == .minimized ? "minimized in the Dock" : now == .noWindow ? "closed" : "behind other windows or on another desktop"), so the user can't see it. Use open with the name \"\(app)\" now, then look at it."
        }
        unseenTold = true
        return "Not finished, and the user hasn't seen that message. \(why) If the goal is about something else, go on with that, or call finish again if it is reached."
    }
    /// It was told so and says it again: the person hears how it is. Only when opening was all they asked for, so what came of anything
    /// else is never lost.
    func stillUnseen(_ pid: pid_t) async -> Outcome? {
        let wanted = Language.toOpen(asked)
        guard unseenTold, wanted.count == Language.steps(asked).count, let (p, now) = await unseen(wanted, pid), now != .notRunning else { return nil }
        return InSight.notInSight(Self.name(p))
    }

    // MARK: a draft that may be sent

    /// Opens the draft and tells which app has it.
    static func openDraft(_ url: URL) async -> pid_t? {
        let how = NSWorkspace.OpenConfiguration(); how.activates = !Behind.on
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: url), let there = try? await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: how) else { return nil }
        for _ in 0..<30 { if there.isFinishedLaunching, !how.activates || NSWorkspace.shared.frontmostApplication?.processIdentifier == there.processIdentifier { break }; try? await Task.sleep(for: .milliseconds(100)) }
        return there.processIdentifier
    }
    /// Whether these keys may send the email this task drafted: Mail's own, Gmail's and Outlook's, and Return or Space on a Send button.
    func sendsDraft(keys k: String, _ pid: pid_t) -> Bool {
        guard draftIn == pid else { return false }
        return ["cmd+shift+d", "cmd+return", "cmd+enter", "ctrl+return", "ctrl+enter"].compactMap(KeyCombo.canonical).contains(k)
            || (Policy.returnKeys.union(Policy.spaceKeys).contains(k) && !Self.cursorInText(pid))
    }
    /// It can't be taken back, so it asks whatever the setting.
    func sendsDraft(_ why: String?, unknown: Bool, _ pid: pid_t) -> Bool { draftIn == pid && (why == "send" || unknown) }
}
