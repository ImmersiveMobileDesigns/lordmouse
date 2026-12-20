import SwiftUI
import LordMouseCore

struct PanelView: View {
    @ObservedObject var m: Model
    @FocusState private var typing: Bool
    @FocusState private var steeringFocus: Bool
    @State private var armed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch m.phase {
            case .asking(let q): question(q)
            case .listening: listening
            case .working, .finished: progress
            case .typing: field
            }
        }
        .padding(16)
        .frame(width: Model.panelWidth, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.12)))
    }

    var field: some View {
        Group {
            TextField(m.area != nil ? "What about this area of \(m.appName)?" : "What should happen in \(m.appName)?", text: $m.text, axis: .vertical)
                .textFieldStyle(.plain).font(.title3).lineLimit(1...4).focused($typing)
                .onKeyPress(.return) { m.submit(); return .handled }
                .onAppear { typing = true }
                .accessibilityLabel("Request")
            if m.text.isEmpty, UserDefaults.standard.integer(forKey: "requests") < 20 {
                HStack(spacing: 6) {
                    Text("Try").font(.callout).foregroundStyle(.secondary)
                    ForEach(m.suggestions, id: \.self) { t in
                        Button(t) { m.text = t; typing = true }.buttonStyle(.bordered).controlSize(.small)
                    }
                }
                .accessibilityElement(children: .contain).accessibilityLabel("Suggestions")
            }
            HStack {
                Text(m.canHear && m.hasSpeech ? "Return to go. Hold \(m.shortcutTitle) to talk instead." : "Return to go. Esc closes.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                if m.practice { PracticeTag() }
            }
        }
    }

    var listening: some View {
        Group {
            HStack(spacing: 12) {
                Circle().fill(Color.accentColor).frame(width: 12, height: 12)
                    .scaleEffect(1 + CGFloat(m.level) * 0.9).animation(.easeOut(duration: 0.1), value: m.level)
                (m.text.isEmpty ? Text("Listening…") : Text(verbatim: m.text)).font(.title3).foregroundStyle(m.text.isEmpty ? .secondary : .primary)
            }
            HStack {
                Text(m.talking ? "Pause when you’re done. Say “stop” or press Esc to end." : "Let go when you’re done. Esc cancels.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                if m.practice { PracticeTag() }
                if m.talking { Button("End") { m.endTalking() } }
            }
        }
    }

    /// What it is doing now, while it works.
    var status: some View {
        HStack(spacing: 10) {
            if m.paused { Image(systemName: "pause.circle.fill").foregroundStyle(.orange).accessibilityLabel("Paused") }
            else { ProgressView().controlSize(.small) }
            Text(m.heard.isEmpty ? m.current : m.heard).foregroundStyle(m.heard.isEmpty ? .secondary : .primary).lineLimit(2)
        }
    }

    var controls: some View {
        HStack(spacing: 10) {
            if m.paused, !m.steering { Button("Carry on") { m.resume() } }
            else if !m.steering { Button("Pause") { m.pause(String(localized: "Paused")) } }
            if !m.steering { Button("Change plan…") { m.beginSteer() }.help("Or hold \(m.shortcutTitle) and say it") }
            Button("Stop") { m.stop() }.help("Esc, or tap \(m.shortcutTitle)")
        }
        .fixedSize()
    }

    var progress: some View {
        Group {
            if let who = m.asker {
                Label("\(who) asked: \(m.text)", systemImage: "terminal").font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            ForEach(m.lines) { l in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: l.icon).foregroundStyle(l.color).accessibilityLabel(l.spoken)
                    Text(l.text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
            }
            if m.phase == .working {
                // The buttons beside the line when it keeps room to be read, as in English; below it when their names
                // are longer, as in German. The buttons always keep their whole names.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        status.frame(minWidth: 0, idealWidth: 130, maxWidth: .infinity, alignment: .leading)
                        controls
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        status
                        HStack { Spacer(); controls }
                    }
                }
                if m.steering {
                    TextField("What should change? Like “use the second one” or “also save it”", text: $m.steer)
                        .textFieldStyle(.roundedBorder).focused($steeringFocus)
                        .onSubmit { m.sendSteer() }.onAppear { steeringFocus = true }
                }
                ForEach(Array(m.queued.enumerated()), id: \.offset) { _, q in
                    Label("Next: \(q)", systemImage: "text.append").font(.callout).foregroundStyle(.secondary)
                }
            } else {
                HStack {
                    if m.practice { PracticeTag() }
                    Spacer()
                    if m.talking { Button("End conversation") { m.endTalking() } }
                    else { Button("Ask again") { m.askAgain() }; Button("Close") { m.close() } }
                }
            }
        }
    }

    func question(_ q: Engine.Question) -> some View {
        Group {
            Text("\(q.action)?").font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            // The exact words, in full, so nothing can hide in a long message.
            if let d = q.detail, !d.isEmpty {
                ScrollView {
                    Text(d).font(.system(.body, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(8)
                }
                .frame(maxHeight: d.count > 200 ? 140 : nil).fixedSize(horizontal: false, vertical: d.count <= 200)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel("Exactly this: \(d)")
            }
            Text(q.app == "LordMouse" ? "It can then see and use the apps you allowed, and will still ask you before anything risky." : q.risky ? "In \(q.app). This may be hard to undo." : "In \(q.app).").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("No answer in a minute means no.").font(.callout).foregroundStyle(.tertiary)
                Spacer()
                Button("Don’t do it") { m.answer(false) }.keyboardShortcut(.cancelAction)
                // Ignores clicks until it's sure they're meant for it: see arm().
                Button("Do it") { m.answer(true) }.buttonStyle(.borderedProminent).disabled(!armed)
            }
        }
        .task(id: q.action + (q.detail ?? "")) { await arm() }
        .onDisappear { armed = false }
    }

    /// "Do it" waits a moment, then for the pointer to move. The bar can appear right under a pointer that's
    /// resting on something else, like a chat box, and a click meant for that mustn't approve anything.
    /// With VoiceOver or keyboard navigation on, people may not use the pointer, so they only wait the moment.
    private func arm() async {
        armed = false
        let start = NSEvent.mouseLocation
        try? await Task.sleep(for: .milliseconds(400))
        let pointerless = NSWorkspace.shared.isVoiceOverEnabled || NSApp.isFullKeyboardAccessEnabled
        while !Task.isCancelled, !pointerless {
            let p = NSEvent.mouseLocation
            if hypot(p.x - start.x, p.y - start.y) >= 4 { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        if !Task.isCancelled { armed = true }
    }
}

struct PracticeTag: View {
    var body: some View { Text("Guide Mode: shows where, presses nothing").font(.callout.weight(.medium)).foregroundStyle(.orange) }
}

struct SetupView: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Set up LordMouse").font(.title2.weight(.semibold))
                Text("Your requests stay on this Mac unless you pick a cloud AI in Settings. No account needed, and the screen is never captured unless you allow it.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if m.outsideApplications {
                Label("Drag LordMouse into your Applications folder first, then open it from there. Otherwise macOS can forget it.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if Model.choosesApps {
                row(m.canControl, String(localized: "Control other apps"),
                    m.canControl ? String(localized: "LordMouse can control the apps you picked. Add more in System Settings > Privacy & Security > System & App Protection Override.")
                                 : String(localized: "In System Settings, click + under System & App Protection Override, choose LordMouse, then pick the apps it may control."),
                    String(localized: "Open Settings…")) { m.askAccessibility() }
            } else {
                row(m.canControl, String(localized: "Accessibility", comment: "The macOS privacy setting"), String(localized: "Lets LordMouse read button names and press them."), String(localized: "Allow…")) { m.askAccessibility() }
            }
            row(m.canHear, String(localized: "Microphone"), String(localized: "Used only while you hold \(m.shortcutTitle). You can type instead."), String(localized: "Allow…")) { m.askMicrophone() }
            row(m.hasSpeech, String(localized: "Speech on this Mac"), String(localized: "Apple’s own speech files, kept by macOS."), m.installing ? String(localized: "Getting…") : String(localized: "Get")) { m.installSpeech() }
            if #available(macOS 26, *) {
                row(m.modelProblem == nil, String(localized: "Apple Intelligence"), m.modelProblem ?? String(localized: "Understands requests that aren’t exact button names."), String(localized: "Open Settings")) { m.openIntelligence() }
            } else {
                // Apple Intelligence isn't on this macOS: a cloud AI, or Ollama or LM Studio on this Mac.
                row(Preferences.provider != .onDevice && Preferences.problem() == nil, String(localized: "AI"),
                    Preferences.provider == .onDevice ? String(localized: "Pick an AI to understand requests that aren’t exact button names: Claude, ChatGPT or another, or one that runs on this Mac with Ollama or LM Studio.")
                                                      : (Preferences.problem() ?? String(localized: "Using \(Preferences.provider.label).")),
                    String(localized: "Choose…")) { m.showSettings(tab: 1) }
            }
            sharing
            Divider()
            HStack {
                Text(m.canControl ? "Tap \(m.shortcutTitle) to type, or hold it to talk." : (Model.choosesApps ? "Controlling other apps is the only one you must allow." : "Accessibility is the only one you must allow.")).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Done") { m.closeSetup() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 520)
    }
    /// Optional, and only asked once: anonymous usage counts.
    var sharing: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: m.sharing == true ? "heart.circle.fill" : "heart.circle").font(.title3).foregroundStyle(m.sharing == true ? .pink : .secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Help LordMouse grow (optional)").font(.headline)
                Text(m.sharing == true ? "Thank you. Once a day LordMouse sends anonymous counts. You can turn this off in Settings."
                     : m.sharing == false ? "Not sharing. You can change this in Settings."
                     : "Share anonymous counts once a day: app and macOS versions, which kind of AI you use, and how many requests worked. Never what you say, type or see, or which apps you use. The totals are public at lordmouse.com/stats.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if m.sharing == nil {
                VStack(alignment: .trailing, spacing: 6) {
                    Button("Share") { m.share(true) }.accessibilityLabel("Share anonymous usage counts")
                    Button("No thanks") { m.share(false) }.accessibilityLabel("Don’t share usage counts")
                }
            }
        }
    }

    func row(_ ok: Bool, _ title: String, _ detail: String, _ button: String, _ act: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(ok ? .green : .secondary).accessibilityLabel(ok ? "Ready" : "Not ready")
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.headline); Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Spacer()
            if !ok { Button(button, action: act).accessibilityLabel(Text(verbatim: "\(button) \(title)")) }
        }
    }
}
