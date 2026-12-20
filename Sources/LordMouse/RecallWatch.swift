import AppKit
import LordMouseCore

/// Runs screen memory while LordMouse is open: looks at the window in front, shows that it does, and deletes what is past its days.
@MainActor final class RecallWatch {
    private let item: NSStatusItem
    /// The dot on the icon in the menu bar.
    private(set) var signs = false
    /// Something is saved, on or off, so there is something to search and to delete.
    private(set) var kept = false

    init(_ item: NSStatusItem) {
        self.item = item
        NotificationCenter.default.addObserver(forName: .recallChanged, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.sign(); self?.look() } }
        sign()
    }

    /// Brings the sign up to date. True if it could be seen already: nothing is saved before that, also when a pause ends by itself.
    @discardableResult private func sign() -> Bool {
        let was = signs
        signs = Recall.saves && Recall.shared.trouble == nil
        if signs != was { item.button?.image = MenuBarIcon.image(seen: signs) }
        return was && signs
    }
    private func look() { Task { kept = await Task.detached(priority: .utility) { !Recall.shared.isEmpty }.value } }

    /// Every 8 seconds or less often, when the person did something. Tidied at the start and every hour, also when it is off: what was saved doesn't outstay its days.
    func start() {
        Task.detached(priority: .utility) { [weak self] in
            var tidied = Date.distantPast, pace = RecallPace(), wait = 8.0
            while true {
                if abs(Date().timeIntervalSince(tidied)) > 3600 { tidied = Date(); Recall.shared.tidy(); await self?.look() }
                try? await Task.sleep(for: .seconds(wait)); wait = 8
                guard await self?.sign() == true, AXIsProcessTrusted(), await !Model.locked,
                      let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                      pace.due(front.processIdentifier, Screen.windowTitle(front.processIdentifier), input: RecallPace.lastInput) else { continue }
                let t = ProcessInfo.processInfo.systemUptime, saved = Recall.shared.capture(front.processIdentifier)
                wait = RecallPace.rest(ProcessInfo.processInfo.systemUptime - t)
                if saved, await self?.kept == false { await self?.look() }
            }
        }
    }

    /// For the menu.
    static var status: String {
        if Recall.shared.trouble != nil { return String(localized: "Screen memory can’t save anything now") }
        return Recall.saves ? String(localized: "Screen memory is on") : String(localized: "Screen memory is paused")
    }
}
