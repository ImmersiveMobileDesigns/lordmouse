import SwiftUI
import LordMouseCore

/// Calm warm neutrals with LordMouse's amber for the main action.
enum Look {
    static let amber = Color(red: 245 / 255, green: 158 / 255, blue: 27 / 255)
    static let onAmber = Color(red: 35 / 255, green: 26 / 255, blue: 8 / 255)
    private static func pair(_ light: (Double, Double, Double), _ dark: (Double, Double, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) { a in
            let c = a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.0 / 255, green: c.1 / 255, blue: c.2 / 255, alpha: 1)
        })
    }
    static let top = pair((255, 255, 255), (46, 45, 43)), bottom = pair((250, 249, 246), (42, 41, 39))
    static let field = pair((247, 246, 243), (56, 55, 52)), line = pair((226, 223, 216), (78, 76, 72))
    static let text = pair((31, 30, 28), (238, 236, 232)), dim = pair((112, 108, 101), (158, 154, 146))
    static let button = pair((245, 243, 239), (60, 58, 55)), hover = pair((234, 231, 225), (74, 72, 68))
}

/// The panel's buttons: rounded, amber for the main one.
struct PanelButton: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var on
    @State private var over = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.body.weight(primary ? .semibold : .regular)).lineLimit(1)
            .foregroundStyle(primary ? Look.onAmber : Look.text)
            .padding(.horizontal, 16).frame(minHeight: 32)
            .background(primary ? Look.amber : over ? Look.hover : Look.button, in: Capsule(style: .circular))
            .overlay { if !primary { Capsule(style: .circular).strokeBorder(Look.line) } }
            .overlay { if c.isPressed || (primary && over) { Capsule().fill(.black.opacity(0.1)) } }
            .opacity(on ? 1 : 0.5).contentShape(Capsule()).onHover { over = $0 }
    }
}
/// Beside a result, no taller than its text: it comes a moment later, and nothing should move then.
struct UndoButton: View {
    let what: String, act: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: act) {
            Label("Undo", systemImage: "arrow.uturn.backward").font(.callout.weight(.medium)).foregroundStyle(over ? Look.text : Look.dim).lineLimit(1).fixedSize()
                .padding(.horizontal, 10).background { Capsule().fill(over ? Look.hover : .clear).padding(.vertical, -4) }.contentShape(Capsule().inset(by: -4))
        }
        .buttonStyle(.plain).onHover { over = $0 }.help(what.isEmpty ? Text("Undo") : Text("Take back: \(what)"))
    }
}
/// Just a mark, with a soft circle under the pointer: the microphone and the ✕.
struct MarkButton: View {
    let mark: String, name: LocalizedStringKey, size: CGFloat, act: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: act) {
            Image(systemName: mark).font(.system(size: size * 0.46, weight: .medium)).foregroundStyle(Look.dim).frame(width: size, height: size)
                .background(over ? Look.hover : .clear, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.help(name).accessibilityLabel(name)
    }
}

struct PanelView: View {
    @ObservedObject var m: Model
    @FocusState private var typing: Bool
    @FocusState private var steeringFocus: Bool
    @FocusState private var replying: Bool
    @State private var armed = false
    @State private var pages = Pages()
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Group {
            if m.phase == .typing { bar }
            else if m.strip { strip }
            else {
                UpTo(most: m.highest) { VStack(alignment: .leading, spacing: 12) {
                    header
                    if m.stillBusy { Label(Model.oneAtATime, systemImage: "hourglass").font(.callout).fixedSize(horizontal: false, vertical: true) }
                    switch m.phase {
                    case .asking(let q): question(q)
                    case .listening: listening
                    case .working: working
                    default: finished
                    }
                }
                .padding(16) }
            }
        }
        .buttonStyle(PanelButton())
        .tint(Look.amber).foregroundStyle(Look.text)
        .frame(width: m.strip ? Model.stripWidth : Model.panelWidth, alignment: .leading)
        .onChange(of: m.strip) { m.folded() }
        .background(LinearGradient(colors: [Look.top, Look.bottom], startPoint: .top, endPoint: .bottom), in: shape)
        .overlay(LightEdge(light: m.light, corner: corner, still: still))
    }
    private var corner: CGFloat { m.phase == .typing && !hints && !m.voiceOff ? 28 : 18 }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: corner) }

    // MARK: in a conversation, out of the way — what is said, being done, or was done last

    private var stripLine: String {
        if !m.heard.isEmpty { return "“\(m.heard)”" }
        if let d = m.doubt { return "“\(d.text)”" }
        if m.phase == .working, !m.current.isEmpty { return m.current }
        if !m.current.isEmpty { return m.current }      // "I only caught “sauce”": otherwise it is empty while nothing runs
        if m.phase == .finished, stripAnswer == nil, let l = m.lines.last { return l.text }
        return String(localized: "Listening…")
    }
    /// The answer to the last request, in full: it stays until the next one starts.
    private var stripAnswer: String? {
        guard m.phase == .finished else { return nil }
        let all = m.lines.compactMap { if case .answer(let s) = $0.outcome { s.text } else { nil } }.joined(separator: "\n")
        return all.isEmpty ? nil : all
    }
    var strip: some View {
        VStack(alignment: .leading, spacing: 0) {
            stripRow
            if let a = stripAnswer {
                HStack(alignment: .top, spacing: 8) {
                    UpTo(most: 300) { ScrollView { Text(verbatim: a).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.scrollBounceBehavior(.basedOnSize) }
                    speaker.padding(.vertical, -4)
                }
                .padding(.leading, 14).padding(.trailing, 10).padding(.bottom, 14)
            }
        }
    }
    private var speaker: some View { MarkButton(mark: m.reading ? "speaker.slash" : "speaker.wave.2", name: m.reading ? "Stop reading" : "Read it out loud", size: 26) { m.readAloud() } }
    private var stripRow: some View {
        // It grows upwards, and while a task runs nothing moves the button that stops it: they may just be reaching for that.
        HStack(alignment: m.phase == .working ? .bottom : .top, spacing: 10) {
            icon(24).background { if busy, !still { Glow().scaleEffect(0.7) } }.frame(height: 28)
            Button { m.unfold() } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if m.phase == .finished, m.heard.isEmpty, m.current.isEmpty, stripAnswer == nil, let l = m.lines.last { Image(systemName: l.icon).foregroundStyle(l.color).accessibilityLabel(l.spoken) }
                    VStack(alignment: .leading, spacing: 0) {
                        // Whole, up to a height that leaves the screen alone. A click shows the rest.
                        Text(verbatim: stripLine).font(.callout).lineLimit(16).truncationMode(m.heard.isEmpty ? .tail : .head).fixedSize(horizontal: false, vertical: true)
                        if let d = m.doubt, d.asks, m.heard.isEmpty {
                            Text(verbatim: d.note).font(.caption).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true)
                            // The task goes on meanwhile.
                            if m.phase == .working, !m.current.isEmpty { Text(verbatim: m.current).font(.caption).foregroundStyle(m.paused ? .orange : Look.dim).lineLimit(4).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Show everything")
            if m.doubt != nil, m.heard.isEmpty { Button("It was for you") { m.itWasForMe() }.controlSize(.small).fixedSize().frame(height: 28) }
            if m.doubt?.asks == true, m.heard.isEmpty, m.phase == .working { MarkButton(mark: "xmark", name: "It wasn’t for you", size: 24) { m.leaveItAlone() }.frame(height: 28) }
            if m.phase == .working { MarkButton(mark: "stop.fill", name: "Stop", size: 28) { m.stopTask() }.atOnce { m.stopTask() } }
            else { MarkButton(mark: "xmark", name: "End conversation", size: 28) { m.endTalking() }.atOnce { m.endTalking() } }
        }
        .padding(.leading, 14).padding(.trailing, 10).padding(.vertical, 10)
    }

    // MARK: ready to type — LordMouse's icon, the words and a microphone

    private var hints: Bool { m.practice || (m.text.isEmpty && UserDefaults.standard.integer(forKey: "requests") < 20) }
    var bar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                icon(24)
                TextField(m.area != nil ? "What about this area of \(m.appName)?" : "What can I help you with in \(m.appName)?", text: $m.text, axis: .vertical)
                    .textFieldStyle(.plain).font(.title3).lineLimit(1...4).focused($typing)
                    .onKeyPress(.return) { m.submit(); return .handled }
                    .onAppear { typing = true }
                    .accessibilityLabel("Request")
                if m.canTalk { MarkButton(mark: "mic", name: "Start a conversation", size: 34) { m.talkInstead() } }
            }
            if m.voiceOff { voiceIsOff.padding(.trailing, 6) }
            if hints {
                HStack(spacing: 6) {
                    if m.practice { PracticeTag() }
                    else {
                        // As many as fit whole. Half a sentence is no suggestion.
                        ViewThatFits(in: .horizontal) { tries(3); tries(2); tries(1) }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .contain).accessibilityLabel("Suggestions")
                Text(m.canTalk ? "Return to go. Hold \(m.shortcutTitle) to talk instead." : "Return to go. Esc closes.").font(.callout).foregroundStyle(Look.dim)
            }
        }
        .padding(.leading, 18).padding(.trailing, 12).padding(.vertical, 11).frame(minHeight: 56)
    }

    private func tries(_ n: Int) -> some View {
        HStack(spacing: 6) {
            Text("Try").font(.callout).foregroundStyle(Look.dim)
            ForEach(m.suggestions.prefix(n), id: \.self) { t in
                Button(t) { m.text = t; typing = true }.buttonStyle(.bordered).controlSize(.small).lineLimit(1)
            }
        }
    }

    /// The keys were held to talk, before voice was turned on.
    private var voiceIsOff: some View {
        HStack(spacing: 8) {
            Label("Voice is off. Turn it on, or type.", systemImage: "mic.slash.fill").font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Turn On Voice") { m.setUpVoice() }.buttonStyle(.bordered).controlSize(.small).fixedSize()
        }
    }

    // MARK: the header — the icon, the app it's about, and what LordMouse is doing

    private var busy: Bool { m.phase == .listening || (m.phase == .working && !m.paused) || (m.talking && m.phase == .finished) }
    private func icon(_ size: CGFloat) -> some View {
        Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: size, height: size).accessibilityHidden(true)
            .overlay { if !isAsking { MenuSpot { m.openMenu($0) }.help("LordMouse menu") } }
    }
    private var isAsking: Bool { if case .asking = m.phase { true } else { false } }
    private var status: String {
        let doing = switch m.phase {
        case .listening: m.talking ? String(localized: "In a conversation") : String(localized: "Listening…")
        case .working: m.paused ? String(localized: "Paused") : m.thinking ? String(localized: "Thinking…") : String(localized: "Working…")
        case .asking: String(localized: "Needs your OK")
        default: m.talking ? String(localized: "Listening…") : Ending(m.lines.map(\.outcome), waiting: m.waiting).words
        }
        return m.windowName.isEmpty ? doing : doing + "  ·  " + m.windowName
    }
    var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                icon(36).background { if busy, !still { Glow() } }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: m.appName).font(.headline).lineLimit(1)
                    Text(verbatim: status).font(.callout).foregroundStyle(Look.dim).lineLimit(1)
                }
                Spacer(minLength: 8)
                if m.showing { PracticeTag() }
                // While working or asking, Stop and No are the way out instead.
                if (m.phase == .finished || m.phase == .listening) && !m.talking { MarkButton(mark: "xmark", name: "Close", size: 28) { m.stop() } }
            }
            if busy { Sweep(still: still) }
        }
    }

    var listening: some View {
        VStack(alignment: .leading, spacing: 10) {
            doubt
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Circle().fill(Look.amber).frame(width: 12, height: 12)
                    .scaleEffect(1 + CGFloat(m.level) * 0.9).animation(.easeOut(duration: 0.1), value: m.level)
                let words = m.talking ? m.heard : m.text
                (words.isEmpty ? Text("Listening…") : Text(verbatim: words)).font(.title3).foregroundStyle(words.isEmpty ? Look.dim : Look.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            quietly
            if let p = m.sendingTo, Preferences.isRemote(p) { Text("Sending to \(p.companyLabel)").font(.callout).foregroundStyle(Look.dim) }
            if m.talking, !m.current.isEmpty { Text(verbatim: m.current).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true) }
            Text(m.talking ? "Say what to do. Talk any time to change it. Say “that’s all” or tap \(m.shortcutTitle) to end." : "Let go when you’re done. Esc cancels.")
                .font(.callout).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true)
            if m.talking { HStack { Spacer(); Button("End conversation") { m.endTalking() }.atOnce { m.endTalking() } } }
        }
    }

    /// Said while they speak, so they can do something about it.
    @ViewBuilder private var quietly: some View {
        if m.tooQuiet { Label("That’s very quiet. Move closer to the microphone.", systemImage: "mic.badge.xmark").font(.callout).fixedSize(horizontal: false, vertical: true) }
    }

    // MARK: while it works

    /// What was done and answered. When that is longer than the screen it scrolls, and the newest is in sight.
    @ViewBuilder private var results: some View {
        if !m.lines.isEmpty {
            ScrollViewReader { reader in
                ScrollView {
                    // Room above and below for the soft shapes behind the marks, which would be cut off at the edge.
                    VStack(alignment: .leading, spacing: 12) { rows }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6).background(PageSpot(pages: pages))
                }
                .scrollBounceBehavior(.basedOnSize).padding(.vertical, -6)
                .onChange(of: m.lines.last?.id, initial: true) { _, id in if let id { reader.scrollTo(id, anchor: .top) } }
            }
            .layoutPriority(-1)
        }
    }
    private var rows: some View {
        ForEach(m.lines) { l in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: l.icon).foregroundStyle(l.color).accessibilityLabel(l.spoken)
                Text(l.text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                if l.id == m.lines.last?.id, m.phase == .finished {
                    Spacer(minLength: 0)
                    if m.canTakeBack { UndoButton(what: m.undo?.what ?? "") { m.takeBack() } }
                    // No taller than the text beside it.
                    if !m.talking, !l.text.isEmpty { speaker.padding(.vertical, -6).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 } }
                }
            }
            .id(l.id)
        }
    }
    private var asker: some View {
        Group { if let who = m.asker { Label("\(who) asked: \(m.text)", systemImage: "terminal").font(.callout).foregroundStyle(Look.dim).lineLimit(2) } }
    }
    var working: some View {
        VStack(alignment: .leading, spacing: 12) {
            asker
            results
            // What the person is saying mid-task shows in place of the step, so they see it was heard.
            Text(verbatim: m.heard.isEmpty ? m.current : "“\(m.heard)”").foregroundStyle(m.heard.isEmpty ? (m.paused ? .orange : Look.dim) : Look.text)
                .lineLimit(4).fixedSize(horizontal: false, vertical: true)
            quietly
            if m.talking, !m.steering { doubt }
            if let p = m.sendingTo, Preferences.isRemote(p) { Text("Sending to \(p.companyLabel)").font(.callout).foregroundStyle(Look.dim) }
            if m.steering {
                TextField("What should change? Like “also save it”", text: $m.steer)
                    .textFieldStyle(.plain).focused($steeringFocus).onSubmit { m.sendSteer() }.onAppear { steeringFocus = true }
                    .padding(.horizontal, 18).frame(height: 44).background(Look.top, in: Capsule(style: .circular)).overlay(Capsule(style: .circular).strokeBorder(Look.line))
            }
            coming(m.queued + m.upNext)
            HStack(spacing: 10) {
                if m.canTalk, m.canJoin, !m.steering { MarkButton(mark: "mic", name: "Start a conversation", size: 32) { m.talkInstead() } }
                Spacer(minLength: 0)
                if m.steering { Button("Change plan") { m.sendSteer() }.buttonStyle(PanelButton(primary: true)) }
                else {
                    if m.paused { Button("Carry on") { m.resume() } } else { Button("Pause") { m.pause(String(localized: "Paused")) } }
                    if !m.inLive { Button("Change plan…") { m.beginSteer() }.help("Or hold \(m.shortcutTitle) and say it") }
                }
                Button("Stop") { m.steering = false; m.stop() }.atOnce { m.steering = false; m.stop() }.help(m.inLive ? "Stops this step" : "Esc, or tap \(m.shortcutTitle)")
            }
        }
    }

    private func coming(_ all: [String]) -> some View {
        ForEach(Array(all.enumerated()), id: \.offset) { _, q in Label("Next: \(q)", systemImage: "text.append").font(.callout).foregroundStyle(Look.dim) }
    }

    // MARK: when it's done — the result, what it offers next, and a box to reply

    /// Words that may have been for somebody else: with a button for when they weren't.
    @ViewBuilder var doubt: some View {
        if let d = m.doubt {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "“\(d.text)”").fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: d.note).font(.callout).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button("It was for you") { m.itWasForMe() }.buttonStyle(PanelButton(primary: d.asks)).layoutPriority(1)
                if d.asks { MarkButton(mark: "xmark", name: "It wasn’t for you", size: 28) { m.leaveItAlone() } }
            }
        }
    }

    var finished: some View {
        VStack(alignment: .leading, spacing: 12) {
            asker
            doubt
            // How the request was heard, so a wrong answer explains itself.
            if !m.said.isEmpty { Text("You said: “\(m.said)”").font(.callout).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true) }
            results
            coming(m.upNext)
            if let o = m.offer {
                // The whole request, never cut off: pressing the button is asking for all of it. See `Offer`.
                let next = Text("Next: \(o.request)").font(.callout).foregroundStyle(Look.dim).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.leading, 26)
                let beside = o.request.count <= 60
                if !beside { next }
                HStack(spacing: 14) {
                    if beside { next }
                    Spacer(minLength: 0)
                    if o.label == Model.carryOn { Button("Forget It") { m.forgetLeft() }.layoutPriority(1) }
                    Button(o.label) { m.acceptOffer() }.buttonStyle(PanelButton(primary: true)).layoutPriority(1)      // its words are longer in some languages, and the text beside it can wrap
                }
            }
            if m.checkSound { HStack { Spacer(minLength: 0); Button("Sound Settings…") { m.openSound() } } }
            // Only when an AI would have understood it, never after another failure.
            if m.lines.contains(where: \.needsAI) { HStack { Spacer(minLength: 0); Button("Choose an AI…") { m.chooseAI() }.buttonStyle(PanelButton(primary: true)) } }
            if m.talking {
                if !m.heard.isEmpty { Text(verbatim: "“\(m.heard)”") }
                else if !m.current.isEmpty { Text(verbatim: m.current).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true) }
                HStack {
                    Label("Listening…", systemImage: "mic").font(.callout).foregroundStyle(Look.dim)
                    Spacer()
                    Button("End conversation") { m.endTalking() }.atOnce { m.endTalking() }
                }
            } else if m.thread { if m.voiceOff { voiceIsOff }; reply }
            else { HStack { Spacer(); Button("Ask again") { m.askAgain() } } }
        }
    }
    var reply: some View {
        HStack(spacing: 6) {
            TextField(m.waiting ? "Type your answer…" : "Reply, or ask for the next thing…", text: $m.text, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(1...4).focused($replying)
                .onKeyPress(.return) { m.submit(); return .handled }
                .onKeyPress(keys: [.pageUp, .pageDown]) { pages.turn(down: $0.key == .pageDown); return .handled }
                .accessibilityLabel(m.waiting ? "Your answer" : "Reply")
            if m.canTalk { MarkButton(mark: "mic", name: "Start a conversation", size: 32) { m.talkInstead() } }
        }
        .padding(.leading, 18).padding(.trailing, 6).padding(.vertical, 6).frame(minHeight: 44)
        .background(Look.top, in: RoundedRectangle(cornerRadius: 22)).overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(replying ? Look.amber : Look.line))
        .onChange(of: m.replies) { replying = true }
    }

    func question(_ q: Engine.Question) -> some View {
        Group {
            Text("\(q.action)?").font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            // The exact words, in full, so nothing can hide in a long message.
            if let d = q.detail, !d.isEmpty { ExactWords(words: d) }
            if let n = q.note { Text(n).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true) }
            // No ring shows the place then: it would be around something else.
            if m.behind {
                HStack(spacing: 8) {
                    Label("\(q.app) is behind your other windows, so the ring can’t show where.", systemImage: "macwindow.on.rectangle").font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Show It") { m.showPlace() }.buttonStyle(.bordered).controlSize(.small).fixedSize()
                }
            }
            if m.isAnswering { Label { m.heard.isEmpty ? Text("Listening…") : Text(verbatim: "“\(m.heard)”") } icon: { Image(systemName: "mic") }.fixedSize(horizontal: false, vertical: true) }
            else if let h = m.yesHint {
                Label(h == .unsure ? "I’m not sure I heard a yes. Say it again, or press the button." : h == .button ? "Press the button to say yes." : "Say just “yes” or “no”, or press a button.", systemImage: "ear")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Text(Engine.Question.noAnswer(minutes: m.minutesToAnswer)).font(.callout).foregroundStyle(Look.dim)
                Spacer()
                Button("Don’t do it") { m.answer(false) }.keyboardShortcut(.cancelAction)
                // Ignores clicks until it's sure they're meant for it: see arm().
                Button("Do it") { m.answer(true) }.buttonStyle(PanelButton(primary: true)).disabled(!armed)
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

/// A soft glow that breathes around the icon while LordMouse is busy, amber shading to orange.
struct Glow: View {
    @State private var on = false
    var body: some View {
        Circle().fill(RadialGradient(colors: [Look.amber.opacity(0.7), Color(red: 1, green: 0.44, blue: 0.26).opacity(0.25), .clear], center: .center, startRadius: 10, endRadius: 28))
            .frame(width: 56, height: 56).scaleEffect(on ? 1.08 : 0.88).opacity(on ? 1 : 0.6)
            .onAppear { withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { on = true } }
            .accessibilityHidden(true)
    }
}
/// A thin track under the header with a highlight sweeping across it. Without motion, just the track.
struct Sweep: View {
    let still: Bool
    @State private var on = false
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Look.amber.opacity(0.15)).overlay(alignment: .leading) {
                LinearGradient(colors: [Look.amber.opacity(0), Color(red: 1, green: 0.44, blue: 0.26), Look.amber.opacity(0)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: g.size.width / 3).offset(x: still ? g.size.width / 3 : on ? g.size.width : -g.size.width / 3)
            }
            .clipShape(Capsule())
            .onAppear { if !still { withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) { on = true } } }
        }
        .frame(height: 3).accessibilityHidden(true)
    }
}
