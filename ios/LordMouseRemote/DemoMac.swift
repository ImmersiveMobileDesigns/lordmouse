import SwiftUI

/// A pretend Mac, so the app can be tried without one: pairing, asking, the Mac's questions and a lost connection.
/// Nothing leaves the phone, and what happens is drawn in DemoScreen below.
@MainActor final class DemoMac {
    static let code = "4827"
    static let examples = ["Turn on Dark Mode", "Email Sam that I’m running late", "Empty the Trash", "What’s on my calendar today?", "Open lordmouse.com in Safari"]
    static let email = "Hi Sam, I’m running about ten minutes late. Please start without me."

    /// What the pretend Mac shows.
    struct Screen: Equatable {
        enum Window: Equatable { case settings, site, email(written: Bool, sent: Bool), calendar, trash }
        var dark = false, trashFull = true
        var window: Window?
    }
    /// One request the demo knows, step by step. The words are the ones LordMouse on the Mac uses.
    private struct Script { let app: String, steps: [Step] }
    private enum Step { case did(String, (inout Screen) -> Void = { _ in }), ask(String, String? = nil) }

    private var job: Task<Void, Never>?
    private var reply: CheckedContinuation<Bool, Never>?

    func run(_ r: String, on link: MacLink) {
        stop()
        guard let s = script(for: r.lowercased()) else {
            link.show(phase: "finished", lines: [.init(ok: false, text: "The demo only knows the examples below. With your own Mac, ask for anything.")])
            return
        }
        link.show(phase: "working", app: s.app, now: r)
        job = Task {
            var lines: [MacLink.Line] = []
            for (n, step) in s.steps.enumerated() {
                guard await pause(1) else { return }
                switch step {
                case .did(let said, let change):
                    change(&link.demoScreen); lines.append(.init(ok: true, text: said))
                    if n == s.steps.count - 1 { link.show(phase: "finished", app: s.app, lines: lines) }
                    else { link.show(phase: "working", app: s.app, now: r, lines: lines) }
                case .ask(let q, let detail):
                    link.show(phase: "asking", app: s.app, now: r, lines: lines, question: .init(id: n, text: "\(q) in \(s.app)", detail: detail))
                    let yes = await withCheckedContinuation { reply = $0 }
                    guard !Task.isCancelled else { return }
                    guard yes else { link.show(phase: "finished", app: s.app, lines: lines + [.init(ok: false, text: "Cancelled. Nothing was done.")]); return }
                    link.show(phase: "working", app: s.app, now: r, lines: lines)
                }
            }
        }
    }
    private func pause(_ s: Double) async -> Bool { try? await Task.sleep(for: .seconds(s)); return !Task.isCancelled }

    func answer(_ yes: Bool) { reply?.resume(returning: yes); reply = nil }
    func stop() { job?.cancel(); job = nil; answer(false) }

    private func script(for r: String) -> Script? {
        if r.contains("dark mode") || r.contains("light mode") {
            let dark = r.contains("dark mode") && !r.contains("off")
            return Script(app: "System Settings", steps: [.did("Opened System Settings"), .did("Pressed Appearance") { $0.window = .settings }, .did(dark ? "Pressed Dark" : "Pressed Light") { $0.dark = dark }])
        }
        if r.contains("sam") || r.contains("mail") {
            return Script(app: "Mail", steps: [
                .did("Opened Mail"), .did("Typed “Sam” in To") { $0.window = .email(written: false, sent: false) },
                .ask("Type this in Message", Self.email), .did("Typed “\(Self.email)” in Message") { $0.window = .email(written: true, sent: false) },
                .ask("Press Send"), .did("Pressed Send") { $0.window = .email(written: true, sent: true) }])
        }
        if r.contains("trash") {
            return Script(app: "Finder", steps: [.did("Opened Finder") { $0.window = .trash }, .ask("Press Empty Trash"), .did("Pressed Empty Trash") { $0.trashFull = false }])
        }
        if r.contains("calendar") {
            return Script(app: "Calendar", steps: [.did("Opened Calendar") { $0.window = .calendar }, .did("You have two things today: a stand-up at 10 and lunch with Sam at 1.")])
        }
        if r.contains("safari") || r.contains("lordmouse") {
            return Script(app: "Safari", steps: [.did("Opened Safari") { $0.window = nil }, .did("Opened lordmouse.com") { $0.window = .site }])
        }
        return nil
    }
}

/// The pretend Mac's screen, drawn simply so nobody takes it for a real one.
struct DemoScreen: View {
    let screen: DemoMac.Screen
    private var ink: Color { screen.dark ? .white : Color(white: 0.12) }
    private var card: Color { screen.dark ? Color(white: 0.16) : .white }

    var body: some View {
        ZStack {
            LinearGradient(colors: screen.dark ? [Color(red: 0.20, green: 0.15, blue: 0.29), Color(red: 0.09, green: 0.07, blue: 0.11)]
                                               : [Color(red: 1, green: 0.95, blue: 0.82), Color(red: 1, green: 0.82, blue: 0.48)], startPoint: .top, endPoint: .bottom)
            VStack { HStack(spacing: 6) { Text("Demo Mac").font(.system(size: 10, weight: .semibold)); Spacer(); Image("Mark").resizable().frame(width: 14, height: 14).clipShape(RoundedRectangle(cornerRadius: 3)) }
                .foregroundStyle(ink).padding(.horizontal, 12).padding(.vertical, 5).background(card.opacity(0.55)); Spacer() }
            if let w = screen.window { window(w).transition(.scale(scale: 0.92).combined(with: .opacity)) }
            VStack(spacing: 2) {
                Image(systemName: screen.trashFull ? "trash.fill" : "trash").font(.system(size: 20))
                Text(screen.trashFull ? "3 items" : "Empty").font(.system(size: 9))
            }
            .foregroundStyle(ink).padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .frame(height: 200)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary.opacity(0.15)))
        .animation(.easeInOut(duration: 0.35), value: screen)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("The pretend Mac’s screen")
        .accessibilityValue(spoken)
    }

    private func window(_ w: DemoMac.Screen.Window) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            switch w {
            case .settings:
                Text("Appearance").font(.system(size: 13, weight: .bold))
                ForEach([false, true], id: \.self) { dark in
                    Label(dark ? "Dark" : "Light", systemImage: screen.dark == dark ? "largecircle.fill.circle" : "circle").font(.system(size: 12))
                }
            case .site:
                Text("lordmouse.com").font(.system(size: 10)).padding(.horizontal, 10).padding(.vertical, 3).background(ink.opacity(0.08), in: Capsule()).frame(maxWidth: .infinity)
                Image("Mark").resizable().frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 10)).frame(maxWidth: .infinity)
                Text("Ask your Mac in plain words").font(.system(size: 13, weight: .bold)).frame(maxWidth: .infinity)
            case .email(let written, let sent):
                Text(sent ? "Sent" : "New email").font(.system(size: 13, weight: .bold))
                Text("To: Sam").font(.system(size: 10))
                Text(written ? DemoMac.email : " \n ").font(.system(size: 10)).fixedSize(horizontal: false, vertical: true)
            case .calendar:
                Text("Today").font(.system(size: 13, weight: .bold))
                event("10", "Stand-up"); event("1", "Lunch with Sam")
            case .trash:
                Text("Trash").font(.system(size: 13, weight: .bold))
                if screen.trashFull { ForEach(["Old draft", "Screenshot", "Receipt copy"], id: \.self) { Label($0, systemImage: "doc").font(.system(size: 11)) } }
                else { Text("Nothing here").font(.system(size: 11)).opacity(0.7) }
            }
        }
        .foregroundStyle(ink)
        .padding(12).frame(width: 230, alignment: .leading)
        .background(card, in: RoundedRectangle(cornerRadius: 10)).shadow(color: .black.opacity(0.2), radius: 8, y: 3)
        .offset(x: -14, y: 11)
    }
    private func event(_ time: String, _ name: String) -> some View {
        HStack { Text(time).fontWeight(.bold).frame(width: 18, alignment: .trailing); Text(name) }
            .font(.system(size: 11)).padding(.vertical, 5).padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading).background(Color("Amber").opacity(0.3), in: RoundedRectangle(cornerRadius: 6))
    }

    private var spoken: String {
        let w = switch screen.window {
        case nil: "No windows open."
        case .settings: "System Settings shows Appearance."
        case .site: "Safari shows lordmouse.com."
        case .email(_, let sent): sent ? "The email to Sam is sent." : "An email to Sam, not sent yet."
        case .calendar: "Calendar shows today."
        case .trash: "The Trash is open."
        }
        return "\(w) \(screen.dark ? "Dark Mode is on." : "Dark Mode is off.") \(screen.trashFull ? "3 items in the Trash." : "The Trash is empty.")"
    }
}
