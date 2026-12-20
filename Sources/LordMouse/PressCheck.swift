import AppKit
import LordMouseCore
import SwiftUI

/// Whether LordMouse can really press buttons, and what Setup is waiting for. Setup and Settings show the same one.
@MainActor final class PressCheck: ObservableObject {
    @Published var pressing = false
    @Published var result: PressTest.Result?
    /// The person was sent to System Settings, and Setup waits for what they do there.
    @Published var wait: PermissionWait?
    /// They have been there for a while and nothing has changed.
    @Published var late = false
    var placed = false                         // Setup already stands beside System Settings
    var choosesApps = Model.choosesApps        // test pictures show both kinds of macOS
    var used: [(pid: pid_t, id: String)] = []  // the apps that were in front since Setup opened
}

extension Model {
    // MARK: waiting for macOS

    /// Sends the person to System Settings. Setup stays in view, and moves on by itself once macOS says yes.
    func goToSystemSettings(_ need: PermissionWait.Need = .permission) {
        // Asked again for the same thing: the 45 seconds go on.
        if check.wait?.need != need { check.wait = PermissionWait(need); check.late = false }
        check.placed = false
        if !Self.quiet { askAccessibility() }
    }
    func stopWaiting() {
        setup?.level = .normal
        guard check.wait != nil else { return }
        check.wait = nil; check.late = false
    }

    /// Once a second while Setup is open.
    func lookAgain() {
        let had = canControl
        refresh()
        guard guide.step == .permissions else { stopWaiting(); return }
        guard var w = check.wait else {
            if !had, canControl { bringSetupBack() }                    // allowed without our button
            return
        }
        // It floats only once System Settings is there: before that, macOS may be showing its own question.
        if !check.placed, let setup, let pid = Self.running(SetupPlace.systemSettings)?.processIdentifier, let f = Self.windowFrame(pid) {
            check.placed = true; setup.level = .floating
            Self.stand(setup, beside: f, spare: SetupPlace.sidebar, keep: SetupPlace.side(for: w.need, picksApps: check.choosesApps))
            setup.orderFrontRegardless()
        }
        let calculator = w.need == .calculator && Self.running(PressTest.calculator).map { !Screen.blocked($0.processIdentifier) } ?? false
        let over = w.isOver(trusted: canControl, calculator: calculator)
        if over { check.result = nil; stopWaiting(); bringSetupBack(); return }
        if check.wait != w { check.wait = w }
        if !check.late, w.needsHelp() { check.late = true }
    }

    // MARK: the real test

    /// Presses 7 in Calculator, and keeps how that went. `window` makes room for Calculator, then comes back to show it.
    func pressSeven(from window: NSWindow?) async {
        guard !busy, !check.pressing else { return }
        let last = check.result
        stopWaiting(); check.pressing = true; check.result = nil
        let r = await PressTest.run(picksApps: Self.choosesApps, inFront: !Self.quiet, onTarget: { f in Task { @MainActor in self.ring.show(f) } }) { pid in
            guard !Self.quiet, let window, window.isVisible else { return }
            if let f = Self.windowFrame(pid) { Self.stand(window, beside: f); window.orderFrontRegardless() }
            try? await Task.sleep(for: .milliseconds(700))      // long enough to look at Calculator first
        }
        check.pressing = false; check.result = PressTest.next(after: last, r)
        refresh()
        guard !Self.quiet, let window, window.isVisible else { return }
        NSApp.activate(); window.orderFrontRegardless(); window.makeKey()
    }
    /// The same test from Settings.
    func checkFromSettings() { Task { await pressSeven(from: settings) } }

    // MARK: other apps' windows

    static func running(_ id: String) -> NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: id).first }
    /// Where an app's front window is, measured from the bottom left. macOS tells this without any permission.
    static func windowFrame(_ pid: pid_t) -> CGRect? {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        for w in list where w[kCGWindowLayer as String] as? Int == 0 && w[kCGWindowOwnerPID as String] as? pid_t == pid {
            if let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.width > 150, r.height > 150 { return Ring.cocoa(r) }
        }
        return nil
    }
    static func stand(_ w: NSWindow, beside other: CGRect, spare: CGFloat = 0, keep: SetupPlace.Side = .right) {
        func shared(_ s: NSScreen) -> CGFloat { let r = s.frame.intersection(other); return r.isNull ? 0 : r.width * r.height }
        guard let screen = NSScreen.screens.max(by: { shared($0) < shared($1) }) else { return }
        w.setFrameOrigin(SetupPlace.beside(other, window: w.frame, screen: screen.visibleFrame, spare: spare, keep: keep))
    }

    // MARK: before and after Setup

    func noteUsed(_ a: NSRunningApplication?) {
        guard let a, a.activationPolicy == .regular, a.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        check.used.append((a.processIdentifier, a.bundleIdentifier ?? ""))
    }
    /// The app the person was using before Setup, or Finder when that one has closed.
    func appBeforeSetup() -> NSRunningApplication? {
        let open = check.used.filter { NSRunningApplication(processIdentifier: $0.pid)?.isTerminated == false }
        return SetupPlace.handBack(open).flatMap { NSRunningApplication(processIdentifier: $0) } ?? Self.running("com.apple.finder")
    }
    /// Setup closed: the person's own app comes to the front again, so the first request is about that and not "this app".
    func handBack() {
        guard !busy, let a = appBeforeSetup() else { return }
        let front = NSWorkspace.shared.frontmostApplication
        // They are already somewhere else: leave them there.
        guard front == nil || front?.processIdentifier == ProcessInfo.processInfo.processIdentifier || front?.bundleIdentifier == SetupPlace.systemSettings else { return }
        target = a.processIdentifier; appName = a.localizedName ?? appName
        guard !Self.quiet, ![settings, history, recallWindow].contains(where: { $0?.isVisible == true }) else { return }
        DispatchQueue.main.async { NSApp.yieldActivation(to: a); a.activate(from: .current) }      // once the window has gone
    }
}
