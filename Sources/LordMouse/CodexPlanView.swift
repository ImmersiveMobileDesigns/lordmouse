import AppKit
import LordMouseCore
import SwiftUI

/// Whether Codex is on this Mac and signed in, read from its own record. Nothing is asked online.
@MainActor final class CodexPlan: ObservableObject {
    @Published private(set) var installed = Codex.program() != nil
    @Published private(set) var signedIn: Bool?
    @Published private(set) var words = ""
    @Published private(set) var charged = Codex.charged
    /// Said wherever the plan is offered, when requests would cost money after all.
    static var chargedNote: String { String(localized: "Codex is set to use your own API key, not a ChatGPT plan. Each request is charged there.") }
    /// It is there, but not known to work: signing in again and checking the connection may both be the way on.
    @Published private(set) var unsure = false
    /// The sign-in stopped being one that works, so what an earlier check said no longer holds.
    var onWorse: () -> Void = {}
    private var reading = false, again = false

    var ready: Bool { installed && (signedIn == true || unsure) }

    func look() {
        installed = Codex.program() != nil
        guard installed else { if signedIn != nil { onWorse() }; (signedIn, words, unsure) = (nil, "", false); return }
        // A read that began before the person signed in can't tell: another one follows it.
        guard !reading else { again = true; return }
        reading = true
        Task {
            repeat {
                again = false
                let a = await Codex.account()
                guard !again else { continue }
                if signedIn == true, !a.signedIn { onWorse() }
                (signedIn, words, unsure, charged) = (a.signedIn, a.words.text, a.standing == .unsure, Codex.charged)
            } while again
            reading = false
            if Codex.program() == nil { look() }
        }
    }
    func signIn() { do { try Codex.signIn() } catch { words = error.localizedDescription } }
}

/// Three steps to use a ChatGPT plan: install Codex, sign in, check the connection. A step waits until the one
/// before it is done, and the page catches up when the person comes back to the window.
struct CodexPlanSteps: View {
    @ObservedObject var plan: CodexPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            step(1, String(localized: "Install Codex"), plan.installed ? String(localized: "Codex is on this Mac.") : String(localized: "A free program from OpenAI. Its page shows one line to paste in Terminal."), done: plan.installed) {
                if !plan.installed {
                    Button("How to install…") { NSWorkspace.shared.open(Codex.installPage) }
                    Button("Look again") { plan.look() }
                }
            }
            step(2, String(localized: "Sign in to Codex"),
                 !plan.installed ? String(localized: "After step 1.") : plan.signedIn == nil ? String(localized: "Checking Codex’s sign-in…") : plan.signedIn == true && plan.charged ? CodexPlan.chargedNote : plan.words, done: plan.signedIn == true) {
                if plan.installed { Button(plan.signedIn == true ? "Switch account…" : "Open Codex to sign in…") { plan.signIn() }.help("Opens Codex in Terminal, then ChatGPT’s sign-in page in your browser. It’s Codex’s own sign-in, and LordMouse never sees it.") }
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
