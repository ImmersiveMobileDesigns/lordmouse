import AppKit
import LordMouseCore
import SwiftUI

/// Setup, step 3: which AI works out what the person means.
extension SetupView {
    static let common: [Cloud.Provider] = [.codex, .claude, .openAI, .gemini, .openRouter]
    /// Where Permissions leads: past this step when there's nothing to decide.
    var afterPermissions: SetupStep { .afterPermissions(onDevice: m.modelProblem == nil, using: Preferences.provider) }
    var back: SetupStep? { s.step.back(skippedAI: afterPermissions != .ai && !s.sawAI) }
    var others: [Cloud.Provider] { Cloud.Provider.allCases.filter { $0 != .onDevice && $0 != .claudeCode && !s.here.contains($0) } }

    @ViewBuilder var ai: some View {
        if let why = m.modelProblem {
            heading("Pick your AI", "It works out what you mean. Without one, LordMouse follows exact words, like “press Send” or “open Safari”.")
            VStack(alignment: .leading, spacing: 8) {
                // The same choice as Apple Intelligence: once that's ready, it takes over from exact words by itself.
                card(.onDevice, String(localized: "Exact words only"), OwnKey.goesOut ?? String(localized: "Works now. Nothing leaves this Mac. You can add an AI later in Settings."), Tile(symbol: "character.cursor.ibeam", color: .gray))
                notReady(why)
            }
            if s.here.contains(where: { $0 != .claudeCode }) { VStack(alignment: .leading, spacing: 8) { onThisMac; found } }
        } else {
            heading("Pick your AI", "It works out what you mean. Use one that’s already on this Mac, or add your own key. No account with LordMouse needed.")
            VStack(alignment: .leading, spacing: 8) {
                onThisMac
                card(.onDevice, String(localized: "Apple Intelligence"), OwnKey.goesOut ?? String(localized: "Apple Intelligence understands requests on this Mac, so they never leave it. Pick a cloud AI for longer, multi-step tasks."), Tile(symbol: "sparkles", color: .purple))
                found
            }
        }
        claudePlan
        VStack(alignment: .leading, spacing: 10) {
            Text("Or add another").font(.headline).accessibilityAddTraits(.isHeader)
            // On one line if they fit. In some languages they need two.
            let chips = others.filter(Self.common.contains)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { ForEach(chips, id: \.self) { chip($0) }; more }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) { ForEach(chips.prefix(3), id: \.self) { chip($0) } }
                    HStack(spacing: 8) { ForEach(chips.dropFirst(3), id: \.self) { chip($0) }; more }
                }
            }
            // One picked from the menu gets a line of its own: its name can be long.
            if others.contains(s.choice.provider), !Self.common.contains(s.choice.provider) { chip(s.choice.provider) }
            if s.choice.provider != .onDevice, s.choice.provider != .claudeCode { details.id(Self.detailsBox) }
        }
        // Back from installing one, like Ollama: it's found without pressing anything.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in s.look() }
    }

    /// A Claude plan is the easiest AI to add, so it has a place of its own, whether or not Claude Code is here yet. The steps
    /// open right under it, and it stays put when the person comes back from installing.
    private var claudePlan: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your Claude plan").font(.headline).accessibilityAddTraits(.isHeader)
            card(.claudeCode, String(localized: "Use my Claude plan"),
                 !s.here.contains(.claudeCode) ? String(localized: "Have Claude Pro or Max? No API key, nothing to pay per request. It needs Claude Code, a free program from Anthropic: LordMouse shows you the steps.")
                 : ClaudeCode.charged ? ClaudePlan.chargedNote : String(localized: "Uses your Claude plan. No API key, nothing to pay per request."), Tile(symbol: "sparkles", color: .orange))
            if s.choice.provider == .claudeCode { details.id(Self.detailsBox) }
        }
    }

    private var onThisMac: some View {
        HStack {
            Text("Already on this Mac").font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Look again") { s.look(); m.refresh() }.buttonStyle(.link)
        }
    }
    private var found: some View {
        ForEach(s.here.filter { $0 != .claudeCode }, id: \.self) { p in
            card(p, p.label, p == .codex ? Codex.charged ? CodexPlan.chargedNote : String(localized: "Uses your ChatGPT plan. No API key, nothing to pay per request.")
                 : p.needsKey ? String(localized: "Saved in your keychain")
                 : p.sentNote,
                 p == .codex ? Tile(symbol: "sparkles", color: .green) : p.needsKey ? Tile(symbol: "key.fill", color: .blue) : Tile(symbol: "desktopcomputer", color: .teal))
        }
    }
    /// Apple Intelligence while it can't be picked, and why.
    private func notReady(_ why: Brain.NotReady) -> some View {
        HStack(spacing: 12) {
            Tile(symbol: "sparkles", color: .gray)
            VStack(alignment: .leading, spacing: 2) {
                Text("Apple Intelligence").font(.headline)
                Text(verbatim: why.label).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if why.settingsHelp { Button("Open Settings") { m.openIntelligence() }.fixedSize() }
        }
        .padding(12).background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
    }

    func card(_ p: Cloud.Provider, _ title: String, _ detail: String, _ tile: Tile) -> some View {
        let on = s.choice.provider == p
        return Button { if !on { s.pick(p) } } label: {
            HStack(spacing: 12) {
                tile
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).font(.headline)
                    Text(verbatim: detail).foregroundStyle(.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2)
                    .foregroundStyle(on ? AnyShapeStyle(Brand.amber) : AnyShapeStyle(.tertiary)).accessibilityHidden(true)
            }
            .padding(12).contentShape(Rectangle())
            .background(.quaternary.opacity(on ? 0.6 : 0.25), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Brand.amber : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private var more: some View {
        Menu("More…") {
            ForEach(Cloud.Provider.Group.allCases, id: \.self) { g in
                Section(g.label) { ForEach(others.filter { !Self.common.contains($0) && $0.group == g }, id: \.self) { p in Button(p.label) { s.pick(p) } } }
            }
        }.fixedSize()
    }

    func chip(_ p: Cloud.Provider) -> some View {
        let on = s.choice.provider == p
        return Button { if !on { s.pick(p) } } label: {
            HStack(spacing: 5) {
                if on { Image(systemName: "checkmark").font(.caption.weight(.bold)).accessibilityHidden(true) }
                Text(verbatim: p == .custom ? p.label : p == .codex ? String(localized: "Your ChatGPT plan") : p.short)
            }
            .foregroundStyle(on ? Brand.ink : .primary).padding(.horizontal, 10).padding(.vertical, 5)
            .background(on ? AnyShapeStyle(Brand.fill) : AnyShapeStyle(.quaternary), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).fixedSize().accessibilityAddTraits(on ? .isSelected : [])
    }

    var details: some View {
        let p = s.choice.provider
        return VStack(alignment: .leading, spacing: 12) {
            if p == .claudeCode { ClaudePlanSteps(plan: s.plan) }
            if p == .codex { CodexPlanSteps(plan: s.codexPlan) }
            if p.group != .cloud {
                if let t = p.setupNote { Text(verbatim: t).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                LabeledContent("Address") {
                    TextField("Address", text: Binding(get: { s.choice.address }, set: { s.setAddress($0) }), prompt: Text(verbatim: "http://127.0.0.1:1234/v1"))
                        .labelsHidden().textFieldStyle(.roundedBorder)
                }
            }
            HStack {
                if s.asksKey {
                    SecureField("Paste your key", text: $s.key).textFieldStyle(.roundedBorder).onSubmit { Task { await s.check() } }
                } else if p.needsKey {
                    Text("Saved in your keychain").foregroundStyle(.secondary)
                    Button("Use another key") { s.replacing = true }.buttonStyle(.link)
                    Spacer()
                } else if p.optionalKey {
                    SecureField("Key, only if your server asks for one", text: $s.key).textFieldStyle(.roundedBorder).onSubmit { Task { await s.check() } }
                }
                Button(s.checking ? "Checking…" : s.asksKey ? "Check and save" : "Check connection") { Task { await s.check() } }.disabled(!s.canCheck).fixedSize()
            }
            if s.asksKey, let page = p.keyPage { Link("Get your \(p.shortLabel) key…", destination: page).font(.callout) }
            if let r = s.result {
                Text(verbatim: r).font(.callout).foregroundStyle(s.failed ? .red : .green).fixedSize(horizontal: false, vertical: true)
            }
            if s.choice.works || !s.choice.model.isEmpty {
                LabeledContent("Model") {
                    HStack {
                        TextField("Model", text: $s.choice.model, prompt: Text("model name")).labelsHidden().textFieldStyle(.roundedBorder)
                        if !s.models.isEmpty { Menu("Choose") { ForEach(s.models, id: \.self) { id in Button(id) { s.choice.model = id } } }.fixedSize() }
                    }
                }
                if s.choice.works, s.choice.model.isEmpty { Text("Now choose a model.").font(.callout) }
            }
            Text(verbatim: p.sentNote).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14).background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder var aiButtons: some View {
        // Only while the picked AI still needs something, like a key: otherwise Continue does it.
        if !s.choice.ready { Button("Skip") {
            // Nobody chose the one a new Mac starts with, so nobody is left with it when it doesn't work.
            if NewMac.aiIsUnchecked { Preferences.provider = .onDevice }
            s.step = .voice
        }.help(NewMac.aiIsUnchecked ? Text("Picks no AI for now. You can pick one later in Settings.") : Text("Leaves the AI as it is. You can pick one later in Settings.")) }
        Button("Continue") { s.go(to: .voice); if s.step == .voice { s.use(); m.choseAI() } }
            .buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction).disabled(!s.choice.ready)
    }
}

extension Brain.NotReady {
    /// Why, in the person's language, under the name Apple Intelligence: shorter than `said`, which names it.
    var label: String {
        switch self {
        case .oldMacOS: String(localized: "It needs macOS 26 or later.", comment: "Under the name Apple Intelligence")
        case .turnedOff: String(localized: "It’s turned off. You can turn it on in System Settings.", comment: "Under the name Apple Intelligence")
        case .gettingReady: String(localized: "macOS is still getting it ready. This can take a while.", comment: "Under the name Apple Intelligence")
        case .notSupported: String(localized: "This Mac doesn’t support Apple Intelligence.")
        case .unknown: String(localized: "It isn’t available right now.", comment: "Under the name Apple Intelligence")
        }
    }
}
