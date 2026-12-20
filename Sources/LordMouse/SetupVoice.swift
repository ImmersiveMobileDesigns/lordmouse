import AppKit
import Carbon.HIToolbox
import LordMouseCore
import ServiceManagement
import SwiftUI

/// What the last step of Setup shows: whether LordMouse can listen, and whether the person has found the keys.
@MainActor final class VoiceSetup: ObservableObject {
    enum Doing: Equatable {
        /// macOS is asking the person something.
        case asking
        /// Apple's speech files are on their way: how far, 0 to 1, once macOS says.
        case files(Double?)
    }
    enum Login { case off, on, needsOK }

    @Published var state = VoiceState.off
    /// macOS 14 and 15 ask about speech too, in words that don't fit LordMouse.
    @Published var asksAboutSpeech = false
    @Published var doing: Doing?
    /// The speech files didn't come.
    @Published var failed = false
    @Published var held = false        // the shortcut is down right now
    @Published var tapped = false      // it was pressed since Setup opened
    @Published var login = Login.off
    /// How trying the name goes: nothing heard yet, still nothing after a while, heard, or something else was heard.
    enum Calling: Equatable { case waiting, silent, heard, other(String) }
    @Published var byName = false
    @Published var name = ""
    @Published var calling = Calling.waiting
    /// The cursor is in the box for the name, where Return only ends typing.
    @Published var naming = false
    /// The microphone didn't start when they turned it on.
    @Published var noStart = false
    /// Goes up to scroll to the name: it opens below what is on screen.
    @Published var showName = 0
    fileprivate var waiting: Task<Void, Never>?
    /// How long to wait before saying that nothing was heard.
    static var patience = Duration.seconds(12)
    /// What the person was sent to System Settings for. Setup comes back once that has changed.
    var sent: VoiceState?
}

extension Model {
    // MARK: turning voice on

    /// What macOS says now. It asks nothing and gets nothing.
    func lookAtVoice() async {
        let v = voiceSetup
        var files: Voice.Files, asked: String
        repeat { asked = Preferences.listenLanguage; files = await Voice.files() } while asked != Preferences.listenLanguage      // picked another meanwhile
        let state = VoiceState.now(microphone: hasMicrophone, hearing: Voice.hearing, speech: Voice.speech, files: files)
        hasSpeech = files == .here && Voice.speech == .allowed
        if v.state != state { v.state = state }
        let asks = Voice.speech == .notAsked
        if v.asksAboutSpeech != asks { v.asksAboutSpeech = asks }
        if let s = v.sent, s != state { v.sent = nil; if guide.step == .voice { bringSetupBack() } }
    }

    /// The one button: macOS asks what it still has to ask, then the speech files come. It stops at the first no.
    func turnOnVoice() {
        let v = voiceSetup
        guard v.doing == nil else { return }
        v.failed = false
        Task {
            if Voice.hearing == .notAsked { v.doing = .asking; await Voice.askMicrophone() }
            if Voice.hearing == .allowed, Voice.speech == .notAsked { v.doing = .asking; await Voice.askSpeech() }
            if Voice.hearing == .allowed, Voice.speech == .allowed, await Voice.files() == .canGet {
                v.doing = .files(nil)
                do { try await Voice.install { p in Task { @MainActor in if case .files = v.doing, p > 0 { v.doing = .files(p) } } } }
                catch { v.failed = true }
            }
            refresh(); await lookAtVoice()
            v.doing = nil
        }
    }
    /// Another language to listen in: it may still need its speech files, and may write the name in its own way, so that is tried again.
    func listensInAnother() {
        voiceSetup.failed = false
        Task { await lookAtVoice(); updateWake(); if setup?.isVisible == true, guide.step == .voice { lookAtName() } }
    }
    func openVoiceSettings() {
        guard let u = voiceSetup.state.settings else { return }
        voiceSetup.sent = voiceSetup.state
        if !Self.quiet { NSWorkspace.shared.open(u) }
    }
    /// Setup at this step, also when it's already open at another one.
    func showVoiceStep(name: Bool = false) {
        guide.step = .voice; showSetup(.voice); lookAtName()
        guard name, voiceSetup.byName else { return }
        Task { try? await Task.sleep(for: .milliseconds(200)); voiceSetup.showName += 1 }      // once the step is there
    }

    // MARK: the keys

    /// Setup's last step shows the keys going down, so the person sees that these are the ones.
    func noticeKeys(_ down: Bool) {
        guard guide.step == .voice, setup?.isVisible == true else { voiceSetup.held = false; return }
        voiceSetup.held = down
        if down { voiceSetup.tapped = true }
    }

    // MARK: a name to call it by

    /// Until it has worked once, saying the name in Setup only shows that it was heard, and starts nothing.
    var isTryingName: Bool { setup?.isVisible == true && guide.step == .voice && voiceSetup.byName && voiceSetup.calling != .heard }
    func lookAtName() {
        let v = voiceSetup
        v.byName = Self.wakeOn; v.name = Wake.ownName
        v.noStart = false; tryName()
    }
    func callByName(_ on: Bool) {
        let v = voiceSetup
        Self.wakeOn = on
        updateWake()
        v.byName = Self.wakeOn      // off again if the microphone couldn't start
        v.noStart = on && !v.byName
        tryName()
    }
    func nameIt(_ s: String) {
        let n = String(s.prefix(30))
        voiceSetup.name = n
        Wake.name = n
        tryName()
    }
    /// Listens for the name from the start, and says so if nothing comes.
    private func tryName() {
        let v = voiceSetup
        v.calling = .waiting; wake.tryOut(v.byName)
        v.waiting?.cancel(); v.waiting = nil
        guard v.byName else { return }
        v.waiting = Task {
            try? await Task.sleep(for: VoiceSetup.patience)
            if !Task.isCancelled, v.calling == .waiting, isTryingName { v.calling = .silent }
        }
    }
    func nameWorked() { voiceSetup.waiting?.cancel(); voiceSetup.calling = .heard; wake.tryOut(false) }
    func heardAnotherName(_ heard: String) {
        guard isTryingName else { wake.tryOut(false); return }
        // Shown in quotes, so without its full stop, and not a whole speech.
        let t = heard.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if !t.isEmpty { voiceSetup.calling = .other(t.count > 60 ? t.prefix(60).trimmingCharacters(in: .whitespaces) + "…" : t) }
    }
    /// The recogniser writes some names its own way. The person says that this was it.
    func thatWasTheName() {
        guard case .other(let heard) = voiceSetup.calling else { return }
        Wake.learn(heard); nameWorked()
    }

    // MARK: open at login

    func lookAtLogin() {
        voiceSetup.login = switch SMAppService.mainApp.status { case .enabled: .on; case .requiresApproval: .needsOK; default: .off }
    }
    func openAtLogin(_ on: Bool) {
        #if DEBUG
        if Pretended.instead("opening at login") { return }
        #endif
        NewMac.wantsLogin = false
        if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        lookAtLogin()      // what macOS made of it, not what was asked
    }
}

/// Setup, step 4: the shortcut, talking, and staying around.
extension SetupView {
    var voice: some View { VoiceStep(setup: self, m: m, v: m.voiceSetup) }

    /// Optional, and only asked once: anonymous usage counts.
    var sharing: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Tile(symbol: "heart.fill", color: m.sharing == false ? .gray : .pink)
                Text("Help LordMouse grow (optional)").font(.headline)
            }
            // Everything that is sent comes before the buttons, so nobody can press one without passing it.
            Text(m.sharing == true ? "Thank you. Once a day LordMouse sends anonymous counts. You can turn this off in Settings."
                 : m.sharing == false ? "Not sharing. You can change this in Settings."
                 : "Share anonymous counts once a day: a random ID, the app and macOS versions, your language, which kind of AI you use, which options are on, days since you began sharing, and how many requests of each kind there were and how they went. The server adds your country. Never what you say, type or see, which apps you use, or your AI key or model. The totals are public at lordmouse.com/stats.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if m.sharing == nil {
                HStack {
                    Spacer()
                    Button("No thanks") { m.share(false) }.accessibilityLabel("Don’t share usage counts")
                    Button("Share") { m.share(true) }.accessibilityLabel("Share anonymous usage counts")
                }
            }
        }
        .padding(12).background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
    }

    var voiceButtons: some View {
        StartButton(m: m, v: m.voiceSetup)
    }
}

private struct StartButton: View {
    let m: Model
    @ObservedObject var v: VoiceSetup
    var body: some View {
        Button("Start Using LordMouse") { if m.guide.goesOn() { m.finishSetup() } }.buttonStyle(PrimaryButton()).keyboardShortcut(v.naming ? nil : .defaultAction)
    }
}

/// Brings the name part into view when it's turned on, or when Settings opens Setup for it.
struct ShowName: View {
    @ObservedObject var v: VoiceSetup
    let go: () -> Void
    var body: some View { Color.clear.onChange(of: v.showName) { go() } }
}

private struct VoiceStep: View {
    let setup: SetupView
    @ObservedObject var m: Model
    @ObservedObject var v: VoiceSetup
    @StateObject private var keys = KeyRecorder()
    @FocusState private var naming: Bool
    @State private var nameHeight: CGFloat = 0
    @State private var sees = Eyes.allowed

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if keys.current.caps.count > 1 { setup.heading("Do that in any app", "Tap these keys together to type. Hold them to talk.") }
            else { setup.heading("Do that in any app", "Tap this key to type. Hold it to talk.") }
            // Before everything else: further down it would be out of view, and nobody would know before they begin.
            if NewMac.started, !Model.didSetup { startsWith }
            shortcut
            if !m.canControl {
                Label("LordMouse can’t use your apps yet. Go back to Permissions to allow it.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            // Opening at login comes first: the name part grows when it's turned on, and would push it out of view.
            VStack(spacing: 8) { talking; login; if v.state == .on { calling.id(SetupView.nameBox).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { grew(to: $0) } } }
            inCharge
            setup.sharing
        }
        .onAppear { keys.look(); m.lookAtLogin(); m.wake.tryOut(m.isTryingName) }
        .onChange(of: naming) { v.naming = naming }
        // macOS's own shortcuts and login items can have changed meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in keys.look(); m.lookAtLogin(); sees = Eyes.allowed }
        .onDisappear { keys.stop(); v.naming = false; m.wake.tryOut(false) }
    }

    /// On a new Mac much is on that nobody turned on. All of it is said here, before they begin.
    private var startsWith: some View {
        box {
            Tile(symbol: "switch.2", color: .orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("On from the start").font(.headline)
                Text("A cloud AI gets pictures of your whole screen, with password fields blacked out, and is told of past requests and new files that fit your task. LordMouse asks before paying, buying or sending, and before going to a web address you didn’t give. It follows links on pages, deletes, closes and quits without a question. AI agents and phones may ask to connect, and each one needs your yes. LordMouse shows in screenshots, and looks for updates every day.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !sees { Text("macOS has to allow the pictures too.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                HStack {
                    if !sees { Button("Allow Pictures…") { if !Eyes.ask() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) } }.fixedSize() }
                    Button("Change in Settings…") { m.showSettings() }.fixedSize()
                }.padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
    }

    /// How to stop it, and what it never does alone. `Policy` keeps to this whatever is chosen in Settings.
    private var inCharge: some View {
        box {
            Tile(symbol: "hand.raised.fill", color: .blue)
            VStack(alignment: .leading, spacing: 4) {
                Text("You stay in charge").font(.headline)
                Text("Press Esc or \(keys.current.title) to stop it at any time. It always asks before paying or buying, and never types in password fields.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: the keys

    private var shortcut: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Four keys or a long translation: the button goes below them.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { caps; Spacer(minLength: 8); choose }
                VStack(alignment: .leading, spacing: 10) { caps; choose }
            }
            if !keys.note.isEmpty {
                Label { Text(verbatim: keys.note).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "exclamationmark.triangle.fill") }.foregroundStyle(.orange)
            } else if keys.recording {
                Text("Press Esc to keep the ones you have.").foregroundStyle(.secondary)
            } else if v.tapped {
                Label { Text("That’s it. It works in any app.") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }.font(.headline.weight(.medium))
            } else {
                Text("Try it now. If nothing happens, another shortcut may use these keys.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    private var caps: some View {
        HStack(spacing: 8) { ForEach(Array(keys.current.caps.enumerated()), id: \.offset) { _, c in cap(c.symbol, c.name, wide: c.symbol.isEmpty && (keys.current.key == kVK_Space || c.name.count > 3)) } }
            .opacity(keys.recording ? 0.35 : 1)
            .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: keys.current.caps.map(\.name).joined(separator: ", ")))
    }
    @ViewBuilder private var choose: some View {
        if keys.recording { Button("Press the new shortcut…") { keys.stop() }.fixedSize() }
        else { Button("Choose Other Keys…") { keys.start() }.fixedSize() }
    }
    private func cap(_ symbol: String, _ name: String, wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: symbol).frame(maxWidth: .infinity, alignment: .trailing)
            Spacer(minLength: 2)
            Text(verbatim: name).font(.callout).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(8).frame(width: wide ? 140 : symbol.isEmpty ? 64 : 84, height: 52)
        .foregroundStyle(v.held ? Brand.ink : .primary)
        .background(v.held ? AnyShapeStyle(Brand.fill) : AnyShapeStyle(Color(nsColor: .textBackgroundColor)), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(v.held ? AnyShapeStyle(Brand.amber) : AnyShapeStyle(.primary.opacity(0.25))))
    }

    // MARK: talking

    private var talking: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) { talk }
            ListensIn(m: m, v: v)
        }
        .padding(12).background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
    }
    @ViewBuilder private var talk: some View {
        Tile(symbol: v.state == .noMicrophone ? "mic.slash.fill" : "mic.fill", color: [.on, .off].contains(v.state) ? .red : .gray)
        VStack(alignment: .leading, spacing: 4) {
            Text("Talk instead of typing").font(.headline)
            about.foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if case .files(let p) = v.doing { if let p { ProgressView(value: min(p, 1)).padding(.top, 2) } else { ProgressView().progressViewStyle(.linear).padding(.top, 2) } }
            if v.failed, v.doing == nil {
                Text("Couldn’t get Apple’s speech files. Check your internet connection and try again.").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        Spacer(minLength: 0)
        action
    }
    private var about: Text {
        switch v.doing {
        case .asking: return Text("Answer the question from macOS.")
        case .files: return Text("Getting Apple’s speech files…")
        case nil: break
        }
        switch v.state {
        case .on: return Text("Voice is on. Hold the keys and say “open Notes”.")
        case .off:
            let how = OwnKey.inUse.map { Text("Hold the keys, say what you want done, and let go. In Settings you chose to listen with your key, so what you say then goes to \($0.provider.companyLabel).") }
                ?? (v.byName ? Text("Hold the keys to talk, or say “\(Wake.phrase)” first. The microphone stays on to hear its name. This Mac turns your speech into words, and nothing is recorded.")
                : Text("LordMouse listens only while you hold the keys. This Mac turns your speech into words, and nothing is recorded."))
            return v.asksAboutSpeech ? Text("\(how) \(Text("macOS will say speech is sent to Apple. LordMouse only uses speech recognition on this Mac, so yours isn’t."))") : how
        case .noMicrophone: return Text("No microphone is connected. Connect one, or pick it under Input in Sound settings. You can type instead.")
        case .microphoneRefused: return Text("macOS doesn’t let LordMouse use the microphone. Turn it on in System Settings. You can type instead.")
        case .speechRefused: return Text("macOS doesn’t let LordMouse turn speech into words. Turn on Speech Recognition for it in System Settings.")
        case .needsDictation: return Text("macOS gets Apple’s speech files with Dictation. Turn on Dictation in System Settings, under Keyboard.")
        case .noLanguage: return Text("macOS can’t turn your language into words on this Mac yet. You can type instead.")
        }
    }
    @ViewBuilder private var action: some View {
        if v.doing != nil { if v.doing == .asking { ProgressView().controlSize(.small) } }
        else if v.state == .on { Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green).accessibilityLabel("Ready") }
        else if v.state == .off { Button(v.failed ? "Try Again" : "Turn On Voice") { m.turnOnVoice() }.fixedSize() }
        else if v.state.settings != nil { Button("Open System Settings") { m.openVoiceSettings() }.fixedSize() }
    }

    // MARK: a name to call it by

    /// The part below the text is what they need next, so it's never left under the edge. When the step opens it stays at its top.
    private func grew(to height: CGFloat) {
        if nameHeight > 0, height > nameHeight, v.byName { v.showName += 1 }
        nameHeight = height
    }
    private var calling: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Tile(symbol: "waveform", color: .indigo)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Call it by name").font(.headline)
                    Text(v.byName ? "The microphone stays on, and macOS shows its orange dot. Until it hears its name, everything is checked on this Mac and never kept or sent."
                                  : "Say “Hey LordMouse” in place of the keys, or give it a name of your own. The microphone then stays on.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if v.noStart { Text("The microphone didn’t start. Try again.").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
                Toggle("Call it by name", isOn: Binding(get: { v.byName }, set: { m.callByName($0) })).labelsHidden().toggleStyle(.switch)
            }
            if v.byName {
                HStack(spacing: 8) {
                    Text("Name").foregroundStyle(.secondary)
                    TextField("Name", text: Binding(get: { v.name }, set: { m.nameIt($0) }), prompt: Text(verbatim: "LordMouse"))
                        .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 200).focused($naming).onSubmit { naming = false }
                }
                HStack(spacing: 8) {
                    switch v.calling {
                    case .waiting: Label { Text("Try it: say “\(Wake.phrase)”.") } icon: { Image(systemName: "mic.fill").foregroundStyle(.orange) }
                    case .silent: Label { Text("Nothing heard yet. Say “\(Wake.phrase)”, or check the microphone under Input in Sound settings.") } icon: { Image(systemName: "mic.slash.fill").foregroundStyle(.orange) }
                    case .heard: Label { Text("It heard you. From now on, say “\(Wake.phrase), open Notes”.") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                    case .other(let heard):
                        if Wake.canLearn(heard) {
                            Label { Text("It heard “\(heard)”. Was that “\(Wake.phrase)”?") } icon: { Image(systemName: "questionmark.circle.fill").foregroundStyle(.orange) }
                            Spacer(minLength: 0)
                            Button("Yes, That Was It") { m.thatWasTheName() }.fixedSize()
                        } else {
                            Label { Text("It heard “\(heard)”. Say only “\(Wake.phrase)”.") } icon: { Image(systemName: "questionmark.circle.fill").foregroundStyle(.orange) }
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12).background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: open at login

    private var login: some View {
        box {
            Tile(symbol: "power", color: .teal)
            VStack(alignment: .leading, spacing: 2) {
                Text("Open LordMouse when you log in").font(.headline)
                Group {
                    if m.outsideApplications { Text("Move LordMouse to your Applications folder first.") }
                    else if v.login == .needsOK { Text("macOS needs your OK. Turn on LordMouse in System Settings, under Login Items.") }
                    else { Text("LordMouse lives in the menu bar, at the top of the screen.") }
                }
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if v.login == .needsOK { Button("Open System Settings") { SMAppService.openSystemSettingsLoginItems() }.fixedSize().padding(.top, 4) }
            }
            Spacer(minLength: 0)
            Toggle("Open LordMouse when you log in", isOn: Binding(get: { v.login != .off }, set: { m.openAtLogin($0) }))
                .labelsHidden().toggleStyle(.switch).disabled(m.outsideApplications && v.login == .off)
        }
    }

    private func box<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 12) { content() }
            .padding(12).background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Which language it listens in. It begins with the Mac's own, and comes before the button that gets the speech files, since each language has its own.
private struct ListensIn: View {
    let m: Model
    @ObservedObject var v: VoiceSetup
    @AppStorage("voice.language") private var language = ""      // `Preferences.listenLanguage`, which Settings can change too
    @State private var all: [(String, String)] = []
    @State private var usual: String?

    var body: some View {
        HStack {
            if !all.isEmpty {
                Picker("Listen in", selection: $language) {
                    // By name: where macOS doesn't know the Mac's own language, it is English.
                    Group { if let usual { Text(verbatim: String(localized: "The Mac’s language") + " · " + usual) } else { Text("The Mac’s language") } }.tag("")
                    Divider()
                    ForEach(all, id: \.0) { Text(verbatim: $0.1).tag($0.0) }
                }
                .disabled(v.doing != nil)      // the files on their way are for the one picked now
            }
        }
        .task { let own = await Voice.usualLanguage(), list = await Voice.languages(); usual = own; all = list }
        .onChange(of: language) { m.listensInAnother() }
    }
}
