import Foundation

/// A pretend Mac, so the app can be tried without one. Nothing leaves the phone.
@MainActor final class DemoMac {
    static let examples = ["Turn on Dark Mode", "Open Safari and go to apple.com", "Empty the Trash", "What’s on my calendar today?"]
    private var job: Task<Void, Never>?
    private var pending: String?

    func run(_ r: String, on link: MacLink) {
        job?.cancel()
        let risky = ["delete", "empty", "pay", "buy", "send", "quit", "trash"].contains { r.lowercased().contains($0) }
        job = Task {
            link.show(phase: "working", app: "Finder", now: r)
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            if risky {
                pending = r
                link.show(phase: "asking", app: "Finder", now: r, question: .init(id: 1, text: "\(r.prefix(1).uppercased() + r.dropFirst()) in Finder", detail: nil))
                return
            }
            finish(r, on: link)
        }
    }

    func answer(_ yes: Bool, on link: MacLink) {
        guard let r = pending else { return }
        pending = nil
        if yes { link.show(phase: "working", app: "Finder", now: r); job = Task { try? await Task.sleep(for: .seconds(0.8)); if !Task.isCancelled { finish(r, on: link) } } }
        else { link.show(phase: "finished", lines: [.init(ok: false, text: "Cancelled.")]) }
    }

    func stop(on link: MacLink) { job?.cancel(); pending = nil; link.show(phase: "finished", lines: [.init(ok: false, text: "Stopped.")]) }

    private func finish(_ r: String, on link: MacLink) {
        let l = r.lowercased()
        let said: String
        if l.contains("calendar") { said = "In the demo, your calendar has a 10:00 stand-up and lunch with Sam at 1." }
        else if l.contains("dark mode") { said = "Turned on Dark Mode." }
        else if l.contains("safari") { said = "Opened Safari and went to apple.com." }
        else if l.contains("trash") { said = "Emptied the Trash." }
        else { said = "Done: \(r)" }
        link.show(phase: "finished", lines: [.init(ok: true, text: said), .init(ok: true, text: "This was the demo. Pair with your Mac to do it for real.")])
    }
}
