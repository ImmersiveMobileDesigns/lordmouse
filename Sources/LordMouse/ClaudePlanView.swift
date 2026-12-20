import AppKit
import LordMouseCore
import SwiftUI

/// Whether Claude Code is on this Mac and signed in, read from its own record. Nothing is asked online.
@MainActor final class ClaudePlan: ObservableObject {
    @Published private(set) var installed = ClaudeCode.program() != nil
    @Published private(set) var signedIn: Bool?
    @Published private(set) var words = ""
    @Published private(set) var charged = ClaudeCode.charged
    /// Said wherever the plan is offered, when requests would cost money after all.
    static var chargedNote: String { String(localized: "Claude Code is set to use your own API key or cloud account, not a Claude plan. Each request is charged there.") }
    /// It is there, but not known to work: signing in again and checking the connection may both be the way on.
    @Published private(set) var unsure = false
    /// The sign-in stopped being one that works, so what an earlier check said no longer holds.
    var onWorse: () -> Void = {}
    private var reading = false, again = false

    var ready: Bool { installed && (signedIn == true || unsure) }

    func look() {
        installed = ClaudeCode.program() != nil
        guard installed else { if signedIn != nil { onWorse() }; (signedIn, words, unsure) = (nil, "", false); return }
        // A read that began before the person signed in can't tell: another one follows it.
        guard !reading else { again = true; return }
        reading = true
        Task {
            repeat {
                again = false
                let a = await ClaudeCode.account()
                guard !again else { continue }
                if signedIn == true, !a.signedIn { onWorse() }
                (signedIn, words, unsure, charged) = (a.signedIn, a.words.text, a.standing == .unsure, ClaudeCode.charged)
            } while again
            reading = false
            if ClaudeCode.program() == nil { look() }
        }
    }
    func signIn() { do { try ClaudeCode.signIn() } catch { words = error.localizedDescription } }
}

/// Three steps to use a Claude plan: install Claude Code, sign in, check the connection. A step waits until the one
/// before it is done, and the page catches up when the person comes back to the window.
struct ClaudePlanSteps: View {
    @ObservedObject var plan: ClaudePlan

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            step(1, String(localized: "Install Claude Code"), plan.installed ? String(localized: "Claude Code is on this Mac.") : String(localized: "A free program from Anthropic. Its page shows one line to paste in Terminal."), done: plan.installed) {
                if !plan.installed {
                    Button("How to install…") { NSWorkspace.shared.open(ClaudeCode.installPage) }
                    Button("Look again") { plan.look() }
                }
            }
            step(2, String(localized: "Sign in to Claude Code"),
                 !plan.installed ? String(localized: "After step 1.") : plan.signedIn == nil ? String(localized: "Checking Claude Code’s sign-in…") : plan.signedIn == true && plan.charged ? ClaudePlan.chargedNote : plan.words, done: plan.signedIn == true) {
                if plan.installed { Button(plan.signedIn == true ? "Switch account…" : "Open Claude Code to sign in…") { plan.signIn() }.help("Opens Claude Code in Terminal, then Anthropic’s sign-in page in your browser. It’s Claude Code’s own sign-in, and LordMouse never sees it.") }
            }
            step(3, String(localized: "Press Check connection"), plan.ready ? String(localized: "It makes sure your plan answers, and lists the models.") : String(localized: "After step 2."), done: false) {}
        }
        .onAppear { plan.look() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in plan.look() }
    }

    func step(_ n: Int, _ title: String, _ detail: String, done: Bool, @ViewBuilder _ buttons: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Group { if done { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Done") } else { Image(systemName: "\(n).circle").foregroundStyle(.secondary).accessibilityHidden(true) } }.imageScale(.large)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.headline)
                Text(verbatim: detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) { buttons() }.fixedSize()
        }
    }
}
