import AppKit
import LordMouseCore
import SwiftUI

/// What the Setup window edits: which step it's on, and the AI being picked.
/// A key is saved once the provider accepts it; the AI itself changes only when the person presses Continue.
@MainActor final class SetupModel: ObservableObject {
    @Published var step = SetupStep.tryIt { didSet { if step == .ai { sawAI = true }; _ = clicks.goesOn() } }
    /// Whether the AI step was shown since Setup opened, so Back from Voice goes there.
    private(set) var sawAI = false
    @Published var choice = SetupChoice(saved: Preferences.provider)
    @Published var key = ""
    @Published var replacing = false          // typing a new key over a saved one
    @Published var models: [String] = []
    @Published var result: String?
    @Published var failed = false
    @Published var checking = false
    /// AIs that need nothing more, or only a model: installed on this Mac, or with a saved key.
    @Published var here: [Cloud.Provider] = []
    private var attempt = 0
    let plan = ClaudePlan()
    let codexPlan = CodexPlan()
    /// The first step: what to try, and how it went.
    @Published var request = String(localized: "open Calculator", comment: "A request to try. It has to work when it is typed: SaidTests checks that.")
    @Published private(set) var trying = false
    @Published private(set) var tried: (ok: Bool, words: String)?

    init() {
        look()
        plan.onWorse = { [weak self] in self?.worse(.claudeCode) }
        codexPlan.onWorse = { [weak self] in self?.worse(.codex) }
    }
    /// The person signed out of the plan that is picked: it needs a new check.
    private func worse(_ p: Cloud.Provider) {
        guard choice.provider == p, !checking else { return }
        choice.works = false; result = nil; failed = false
    }

    private var clicks = SecondClick()
    /// Continue. A double-click doesn't jump over a step nobody has read.
    func go(to next: SetupStep) { if goesOn() { step = next } }
    func goesOn() -> Bool { clicks.goesOn() }

    /// Looks for AIs already on this Mac. It only checks what's installed and which keys exist, and contacts nothing.
    func look() {
        here = Cloud.Provider.allCases.filter { p in
            switch p {
            case .onDevice, .custom: false
            case .claudeCode: ClaudeCode.program() != nil
            case .codex: Codex.program() != nil
            case .ollama: SettingsModel.installed("com.electron.ollama") || ["/opt/homebrew/bin/ollama", "/usr/local/bin/ollama"].contains(where: FileManager.default.isExecutableFile)
            case .lmStudio: SettingsModel.installed("ai.elementlabs.lmstudio")
            default: Keys.has(p)
            }
        }
    }

    func open(_ s: SetupStep) { sawAI = false; step = s; tried = nil; look(); pick(SetupChoice.start(SetupChoice(saved: Preferences.provider))) }

    /// Does what's typed in the first step, if it only opens something. That needs no permission and no AI, and nothing is sent.
    func tryIt() async -> Bool {
        guard !trying else { return false }
        trying = true; tried = nil
        defer { trying = false }
        switch FirstTry.understand(request, apps: Finder_.installed()) {
        case .open(let t):
            let (o, _) = await Finder_.open(t, inFront: !Model.quiet)
            tried = o.ok ? (true, String(localized: "Opened \(t.name).")) : (false, String(localized: "\(t.name) didn’t open. Try “open Notes” instead."))
        case .refused(let why): tried = (false, why.text)
        case .later: tried = (false, String(localized: "For now this opens apps, folders and websites, like “open Notes”. The next step lets LordMouse do the rest."))
        }
        return tried?.ok == true
    }

    func pick(_ p: Cloud.Provider) {
        attempt += 1      // an answer still on its way is for the AI picked before
        choice = SetupChoice(saved: p)
        key = ""; replacing = false; models = []; result = nil; failed = false; checking = false
    }

    func setAddress(_ a: String) {
        guard a != choice.address else { return }
        attempt += 1; checking = false
        choice.address = a; choice.works = false; models = []; result = nil
    }

    var typedKey: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }
    var asksKey: Bool { choice.provider.needsKey && (!choice.hasKey || replacing) }
    var canCheck: Bool { !checking && (!asksKey || !typedKey.isEmpty) && !choice.address.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Asks the provider which models can be used. That proves the key and address work, and only then are they saved.
    func check() async {
        guard canCheck else { return }
        let p = choice.provider, address = choice.address, new = asksKey || p.optionalKey ? typedKey : ""
        attempt += 1; let mine = attempt
        checking = true; result = nil; failed = false
        do {
            let c = Cloud(.init(provider: p, model: choice.model, baseURL: address, key: new.isEmpty ? Keys.get(p) : new))
            var found = try await c.models()
            guard mine == attempt else { return }
            if p == .claude { found = found.filter { $0.hasPrefix("claude-") } }
            if !new.isEmpty {
                guard Keys.set(new, for: p) else { fail(SettingsModel.notSaved); return }
                key = ""; replacing = false; choice.hasKey = true
                NotificationCenter.default.post(name: .keysChanged, object: nil)      // Settings may be open, and says who gets what
            }
            Preferences.setAddress(address, p)
            models = found; choice.works = true
            if choice.model.isEmpty, found.count == 1 { choice.model = found[0] }
            result = Cloud.connected(choice.model, among: found, p).text
        } catch {
            guard mine == attempt else { return }
            choice.works = false
            fail(error.localizedDescription)
            look(at: p)
            return
        }
        checking = false
        look(at: p)
    }
    /// The answer may say more than the program's own record.
    private func look(at p: Cloud.Provider) { if p == .claudeCode { plan.look() }; if p == .codex { codexPlan.look() } }
    private func fail(_ why: String) { result = why; failed = true; checking = false }

    /// Starts using the picked AI. Keys, models and addresses of the others stay saved.
    func use() {
        if choice.provider != .onDevice { Preferences.setModel(choice.model, choice.provider) }
        Preferences.provider = choice.provider
    }
}
