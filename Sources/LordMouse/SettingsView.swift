import AppKit
import Combine
import LordMouseCore
import ServiceManagement
import SwiftUI
import CoreImage.CIFilterBuiltins

/// What the Settings window edits. Saved as soon as it changes; keys go to the keychain.
@MainActor final class SettingsModel: ObservableObject {
    @Published var provider = Preferences.using { didSet { Preferences.provider = provider; load() } }
    @Published var model = "" { didSet { Preferences.setModel(model, provider); if fix == .model, !model.isEmpty { fix = nil } } }
    @Published var address = "" { didSet { Preferences.setAddress(address, provider) } }
    @Published var key = ""
    @Published var hasKey = false
    @Published var models: [String] = []
    @Published var check: String?
    @Published var checkOK = false
    @Published var checking = false
    /// What the chosen AI still needs: Settings opened to get it filled in.
    @Published var fix: Preferences.Missing?
    @Published var sees = Preferences.sees { didSet { Preferences.sees = sees; if sees, !Eyes.allowed { Eyes.ask() }; seen = Eyes.allowed; reads = Preferences.readsWords; if reads { Sight.getReady() } } }
    /// Goes along with `sees` until it is set by itself, so only a real change is written down.
    @Published var reads = Preferences.readsWords { didSet { guard Preferences.readsWords != reads else { return }; Preferences.readsWords = reads; if reads, !Eyes.allowed { Eyes.ask() }; seen = Eyes.allowed; if reads { Sight.getReady() } } }
    @Published var seesWhole = Preferences.seesWhole { didSet { Preferences.seesWhole = seesWhole } }
    @Published var seen = Eyes.allowed
    @Published var speaks = Preferences.speaks { didSet { Preferences.speaks = speaks } }
    @Published var agents = Preferences.agents { didSet { Preferences.agents = agents } }
    @Published var ask = Preferences.ask { didSet { Preferences.ask = ask } }
    @Published var pace = Preferences.pace { didSet { Preferences.pace = pace } }
    @Published var touch = Preferences.touch { didSet { Preferences.touch = touch } }
    @Published var maxSteps = Preferences.maxSteps { didSet { Preferences.maxSteps = maxSteps } }
    @Published var blockedApps = Preferences.blockedApps { didSet { Preferences.blockedApps = blockedApps } }
    @Published var onlyListed = Preferences.onlyListed { didSet { Preferences.onlyListed = onlyListed } }
    @Published var allowedApps = Preferences.allowedApps { didSet { Preferences.allowedApps = allowedApps } }
    @Published var blockedSites = Preferences.blockedSites { didSet { Preferences.blockedSites = blockedSites } }
    @Published var newSite = ""
    @Published var effort = Preferences.effort { didSet { Preferences.effort = effort } }
    @Published var backup = Preferences.backup { didSet { Preferences.backup = backup } }
    @Published var followUps = Preferences.followUps { didSet { Preferences.followUps = followUps } }
    @Published var capOn = Spend.cap > 0 { didSet { if !capOn { Spend.cap = 0 } else if Spend.cap == 0 { cap = 10 } } }
    @Published var cap = Spend.cap > 0 ? Spend.cap : 10 {
        didSet {
            guard capOn else { return }
            // 0 is how "no limit" is kept, so a limit of nothing is a cent, and the field shows it.
            let least = max(0.01, cap)
            Spend.cap = least; if cap != least { cap = least }
        }
    }
    @Published var priceIn = ""
    @Published var priceOut = ""
    @Published var spent = Spend.summary()
    @Published var listenLanguage = Preferences.listenLanguage { didSet { Preferences.listenLanguage = listenLanguage; voices = Mouth.voices(for: speechCode); lookAtOther() } }
    @Published var languages: [(String, String)] = []
    /// Who writes down what is said with the shortcut held, on the person's own key. Empty: this Mac.
    @Published var ownKey = Preferences.ownKey { didSet { Preferences.ownKey = ownKey } }
    @Published var voice = Preferences.voice { didSet { Preferences.voice = voice } }
    @Published var voices: [(String, String)] = []
    @Published var voiceSpeed = Preferences.voiceSpeed { didSet { Preferences.voiceSpeed = voiceSpeed } }
    @Published var instructions = Memory.instructions { didSet { Memory.instructions = instructions } }
    @Published var notes = Memory.notes
    /// A second language, and whether its speech files are on this Mac.
    @Published var otherLanguage = Preferences.otherLanguage { didSet { Preferences.otherLanguage = otherLanguage; lookAtOther() } }
    @Published var otherFiles: Voice.Files?
    @Published var gettingOther = false
    @Published var otherFailed = false
    func lookAtOther() { otherFailed = false; Task { otherFiles = await Voice.otherFiles() } }
    func getOther() { gettingOther = true; otherFailed = false; Task { do { try await Voice.installOther() } catch { otherFailed = true }; gettingOther = false; otherFiles = await Voice.otherFiles() } }
    @Published var keepDays = History.keepDays { didSet { History.keepDays = keepDays; if keepDays == 0 { LeftTasks.erase(); offHistory() } } }
    /// History was turned off: what is only remembered goes too.
    var offHistory: () -> Void = {}
    /// Fewer days, waiting for a yes to delete what is older.
    @Published var fewerHistory: Int?
    @Published var fewerRecall: Int?
    @Published var recall = Recall.on { didSet { Recall.on = recall; if !recall { Recall.pausedUntil = nil } } }
    @Published var recallKept = false
    @Published var recallDays = Recall.keepDays { didSet { Recall.keepDays = recallDays } }
    @Published var wake = Model.wakeOn { didSet { Model.wakeOn = wake; NotificationCenter.default.post(name: .wakeChanged, object: nil) } }
    /// Empty for LordMouse, its own name.
    @Published var wakeName = Wake.ownName { didSet { Wake.name = String(wakeName.prefix(30)) } }
    @Published var panelSize = UserDefaults.standard.integer(forKey: "panel.size") { didSet { UserDefaults.standard.set(panelSize, forKey: "panel.size") } }
    @Published var panelScreen = UserDefaults.standard.string(forKey: "panel.screen") ?? "mouse" { didSet { UserDefaults.standard.set(panelScreen, forKey: "panel.screen") } }
    @Published var dock = UserDefaults.standard.bool(forKey: "dock") { didSet { UserDefaults.standard.set(dock, forKey: "dock"); NotificationCenter.default.post(name: .dockChanged, object: nil) } }
    @Published var showClicks = UserDefaults.standard.object(forKey: "showClicks") as? Bool ?? true { didSet { UserDefaults.standard.set(showClicks, forKey: "showClicks"); NotificationCenter.default.post(name: .arrowChanged, object: nil) } }
    @Published var arrowRests = UserDefaults.standard.bool(forKey: "arrowRests") { didSet { UserDefaults.standard.set(arrowRests, forKey: "arrowRests"); NotificationCenter.default.post(name: .arrowChanged, object: nil) } }
    @Published var beside = UserDefaults.standard.object(forKey: "arrowBeside") as? Bool ?? true { didSet { UserDefaults.standard.set(beside, forKey: "arrowBeside"); NotificationCenter.default.post(name: .arrowChanged, object: nil) } }
    @Published var keepsListening = Preferences.keepsListening { didSet { Preferences.keepsListening = keepsListening } }
    @Published var expected = Preferences.expected { didSet { Preferences.expected = expected } }
    @Published var behind = Preferences.behind { didSet { Preferences.behind = behind } }
    @Published var reusesTabs = Preferences.reusesTabs { didSet { Preferences.reusesTabs = reusesTabs } }
    @Published var pastTasks = Preferences.pastTasks { didSet { Preferences.pastTasks = pastTasks } }
    @Published var tellsPeople = Preferences.tellsPeople { didSet { Preferences.tellsPeople = tellsPeople } }
    @Published var steady = Preferences.steady { didSet { Preferences.steady = steady } }
    @Published var tellsOfFiles = Preferences.tellsOfFiles { didSet { Preferences.tellsOfFiles = tellsOfFiles } }
    @Published var scrollBy = Preferences.scrollBy { didSet { Preferences.scrollBy = scrollBy } }
    @Published var scrollSpeed = Preferences.scrollSpeed { didSet { Preferences.scrollSpeed = scrollSpeed } }
    @Published var stayOpen = Preferences.stayOpen { didSet { Preferences.stayOpen = stayOpen } }
    @Published var showInCapture = Preferences.showInCapture { didSet { Preferences.showInCapture = showInCapture } }
    let plan = ClaudePlan()
    let codexPlan = CodexPlan()
    @Published var freeLinks = UserDefaults.standard.bool(forKey: "links.free") { didSet { UserDefaults.standard.set(freeLinks, forKey: "links.free") } }
    @Published var phone = Relay.on { didSet { Relay.on = phone; NotificationCenter.default.post(name: .phoneChanged, object: nil); if phone { showCode() } } }
    @Published var phones = Relay.phones { didSet { if phones.isEmpty { oldCode = false } else { showCode() } } }
    @Published var oldCode = false
    @Published var phoneCode: NSImage?
    /// Not on the main thread: macOS may ask the person about the Keychain first, and the window would stand still until they answer.
    func showCode() {
        guard Relay.on || !phones.isEmpty else { return }
        Task {
            let (old, code) = await Task.detached { (Relay.codeIsOld, Relay.on ? Relay.pairing() : nil) }.value
            oldCode = old; if let code { phoneCode = Self.qr(code) }
        }
    }
    static var macName: String { Host.current().localizedName ?? "your Mac" }
    /// The pairing code as a QR code. Its secrets are after the #, so they never reach a server.
    static func qr(_ p: Relay.Pairing) -> NSImage? {
        let url = Relay.link(p, name: macName).absoluteString
        let f = CIFilter.qrCodeGenerator(); f.message = Data(url.utf8); f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: .init(scaleX: 8, y: 8)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: out.extent.width / 2, height: out.extent.height / 2))
    }
    func newCode() {
        let a = NSAlert()
        a.messageText = String(localized: "Make a new code?")
        a.informativeText = String(localized: "Every paired phone will need to scan the new code. Do this if someone else may have seen the code.")
        a.addButton(withTitle: String(localized: "Make New Code")); a.addButton(withTitle: String(localized: "Cancel"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        guard Relay.renew() else {
            let b = NSAlert(); b.messageText = String(localized: "The new code couldn’t be saved"); b.informativeText = String(localized: "Your Keychain didn’t let LordMouse write to it. The old code still works."); b.runModal()
            return
        }
        phoneCode = nil; showCode()
        NotificationCenter.default.post(name: .phoneChanged, object: nil, userInfo: ["restart": true])
    }

    var speechCode: String { listenLanguage.isEmpty ? Locale.current.identifier(.bcp47) : listenLanguage }

    enum Profile: String, CaseIterable { case privately, balanced, best, custom
        var title: String {
            switch self {
            case .privately: String(localized: "Private"); case .balanced: String(localized: "Balanced")
            case .best: String(localized: "Best"); case .custom: String(localized: "Custom")
            }
        }
    }
    var profile: Profile {
        if provider == .onDevice { return sees || !ownKey.isEmpty ? .custom : .privately }
        if !sees, effort == .low { return .balanced }
        if sees, effort == .high { return .best }
        return .custom
    }
    func apply(_ p: Profile) {
        switch p {
        case .privately: provider = .onDevice; sees = false; ownKey = ""
        case .balanced: if provider == .onDevice { provider = Preferences.lastCloud }; sees = false; effort = .low
        case .best: if provider == .onDevice { provider = Preferences.lastCloud }; sees = true; effort = .high
        case .custom: break
        }
    }
    func loadSpeech() async {
        languages = await Voice.languages()
        voices = Mouth.voices(for: speechCode)
    }
    func savePrice() {
        guard let i = Self.amount(priceIn), let o = Self.amount(priceOut) else { return }
        Spend.setPrice(.init(input: i, output: o), provider, model); spent = Spend.summary()
    }
    /// "2.5", or "2,5" as most of Europe writes it.
    static func amount(_ s: String) -> Double? { Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")).flatMap { $0 >= 0 && $0.isFinite ? $0 : nil } }
    var knowsPrice: Bool { Spend.price(provider, model) != nil }
    @Published var login = SMAppService.mainApp.status == .enabled {
        didSet { guard login != (SMAppService.mainApp.status == .enabled) else { return }; if login { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() } }
    }

    /// Picks an app with the Open panel and returns its bundle ID.
    func chooseApp() -> String? {
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications"); p.allowedContentTypes = [.application]; p.prompt = String(localized: "Choose")
        guard p.runModal() == .OK, let url = p.url else { return nil }
        return Bundle(url: url)?.bundleIdentifier
    }
    func addSite() {
        var d = newSite.trimmingCharacters(in: .whitespaces).lowercased()
        if let h = URL(string: d.contains("://") ? d : "https://" + d)?.host() { d = h }
        if d.hasPrefix("www.") { d.removeFirst(4) }
        guard d.contains("."), !blockedSites.contains(d) else { return }
        blockedSites.append(d); newSite = ""
    }
    static func appName(_ id: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id
    }
    static func installed(_ id: String) -> Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil }
    static func appIcon(_ id: String) -> NSImage {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)!
    }
    var runningApps: [(String, String)] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap { a in a.bundleIdentifier.map { ($0, a.localizedName ?? $0) } }.sorted { $0.1 < $1.1 }
    }

    private var keys: AnyCancellable?
    init() {
        showCode()
        load(); Links.shared.refresh()
        // A key can be saved elsewhere too: for listening, for live voice and in Setup.
        keys = NotificationCenter.default.publisher(for: .keysChanged).sink { [weak self] _ in MainActor.assumeIsolated { if let self { self.hasKey = Keys.has(self.provider) } } }
        plan.onWorse = { [weak self] in if let self, self.provider == .claudeCode, !self.checking { self.check = nil } }
        codexPlan.onWorse = { [weak self] in if let self, self.provider == .codex, !self.checking { self.check = nil } }
    }

    func load() {
        model = Preferences.model(provider); address = Preferences.address(provider)
        if let p = Spend.custom[provider.rawValue + "/" + model] { priceIn = String(p.input); priceOut = String(p.output) } else { priceIn = ""; priceOut = "" }
        key = ""; hasKey = !Keys.get(provider).isEmpty; check = nil; fix = nil
        models = provider == .claude ? ["claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5", "claude-fable-5-2"] : provider == .claudeCode ? ClaudeCode.models : provider == .codex ? Codex.models : []
    }

    func saveKey() {
        guard !key.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        guard Keys.set(key, for: provider) else { check = Self.notSaved; checkOK = false; return }
        key = ""; hasKey = true; if fix == .key { fix = nil }
        NotificationCenter.default.post(name: .keysChanged, object: nil)
        test()
    }
    static var notSaved: String { String(localized: "Your keychain didn’t save the key. Unlock it and try again.") }
    func removeKey() { Keys.set("", for: provider); hasKey = Keys.has(provider); check = nil; NotificationCenter.default.post(name: .keysChanged, object: nil) }

    /// Asks the provider which models this key can use. Proves the key and address work.
    func test() {
        let c = Cloud(.init(provider: provider, model: model, baseURL: address, key: Keys.get(provider)))
        checking = true; check = nil; if fix == .address || fix == .program { fix = nil }
        Task {
            do {
                let found = try await c.models()
                let useful = provider == .claude ? found.filter { $0.hasPrefix("claude-") } : found
                if !useful.isEmpty { models = useful }
                if model.isEmpty, useful.count == 1 { model = useful[0] }
                check = Cloud.connected(model, among: useful, provider).text; checkOK = true
            } catch { check = error.localizedDescription; checkOK = false }
            checking = false
            if provider == .claudeCode { plan.look() }        // the answer may say more than Claude Code's own record
            if provider == .codex { codexPlan.look() }
        }
    }
    var helper: String { Bundle.main.bundlePath + "/Contents/MacOS/lordmouse-mcp" }
    var command: String { Connect.claudeCommand(helper: helper) }
    var install: String { "sudo mkdir -p /usr/local/bin && sudo ln -sf \"\(helper)\" /usr/local/bin/lordmouse" }
}

struct SettingsView: View {
    @ObservedObject var m: Model
    @ObservedObject var s: SettingsModel
    @State var tab = 0
    @FocusState var box: Preferences.Missing?
    @ObservedObject var links = Links.shared
    /// Setup can change it while this window is open.
    @AppStorage("voice.language") private var savedLanguage = ""

    /// The tab names, in the person's language.
    static let tabs = [String(localized: "General"), String(localized: "AI"), String(localized: "Control"), String(localized: "Apps & Sites"),
                       String(localized: "Memory"), String(localized: "Workflows"), String(localized: "Connections"), String(localized: "Privacy")]
    /// 620 points: the English tab names just fit. Longer names, in German say, make the window wider so none is cut off.
    static let width: CGFloat = {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let names = tabs.reduce(0) { $0 + ($1 as NSString).size(withAttributes: [.font: font]).width }
        let needed = names + CGFloat(tabs.count) * 23 + 22     // the padding in each tab, and the window's edges
        return needed <= 620 ? 620 : (needed + 12).rounded(.up)
    }()

    var body: some View {
        TabView(selection: $tab) {
            general.tabItem { Label(Self.tabs[0], systemImage: "gearshape") }.tag(0)
            ai.tabItem { Label(Self.tabs[1], systemImage: "sparkles") }.tag(1)
            control.tabItem { Label(Self.tabs[2], systemImage: "hand.raised") }.tag(2)
            apps.tabItem { Label(Self.tabs[3], systemImage: "square.grid.2x2") }.tag(3)
            memory.tabItem { Label(Self.tabs[4], systemImage: "brain") }.tag(4)
            WorkflowsView(m: m).tabItem { Label(Self.tabs[5], systemImage: "list.bullet.rectangle") }.tag(5)
            connections.tabItem { Label(Self.tabs[6], systemImage: "point.3.connected.trianglepath.dotted") }.tag(6)
            privacy.tabItem { Label(Self.tabs[7], systemImage: "lock") }.tag(7)
        }
        .frame(width: Self.width, height: 600)
        .task { await s.loadSpeech() }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in s.seen = Eyes.allowed; if m.canControl != Model.trusted { m.refresh() } }
    }

    var general: some View {
        Form {
            Section {
                Picker("Quick setup", selection: Binding(get: { s.profile }, set: { s.apply($0) })) {
                    ForEach(SettingsModel.Profile.allCases.filter { $0 != .custom || s.profile == .custom }, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                note(profileNote)
            }
            Section {
                ShortcutRecorder()
                note("Tap it to type a request, hold it to say one. While LordMouse works, tap it again to stop, or hold it to say what to change.")
                Toggle("Open at login", isOn: $s.login)
                Toggle("Guide Mode: show where, press nothing", isOn: $m.practice)
                note("Good for learning an app: LordMouse points at each step and waits for you to do it.")
            }
            Section("On screen") {
                Picker("Bar size", selection: $s.panelSize) { Text("Compact").tag(0); Text("Regular").tag(1); Text("Large").tag(2) }.pickerStyle(.segmented)
                Picker("Show the bar on", selection: $s.panelScreen) { Text("The screen with the pointer").tag("mouse"); Text("The main screen").tag("main") }
                HStack {
                    note("Drag the bar anywhere; it opens there next time.")
                    Spacer()
                    Button("Put It Back") { UserDefaults.standard.removeObject(forKey: "panel.x"); UserDefaults.standard.removeObject(forKey: "panel.y") }
                }
                Toggle("Stay open after a task", isOn: $s.stayOpen)
                note("The bar keeps the result on screen, with a box to reply or ask for the next thing. Off: it closes by itself once a task has worked.")
                Toggle("Show where it clicks", isOn: $s.showClicks)
                note("LordMouse has a pointer of its own. It glides to what it’s about to use, so you can follow along.")
                if s.showClicks {
                    Toggle("Keep it beside your pointer while it works", isOn: $s.beside)
                    note("A small arrow says whether LordMouse is listening, thinking, working or paused.")
                    if s.beside {
                        Toggle("Also between tasks", isOn: $s.arrowRests)
                        note("The arrow stays beside your pointer all the time. It hides while something fills the screen, like a film or a game.")
                    }
                }
                Toggle("Show LordMouse in the Dock", isOn: $s.dock)
            }
            Section("Talking") {
                Picker("Listen in", selection: $s.listenLanguage) {
                    Text("The Mac’s language").tag("")
                    ForEach(s.languages, id: \.0) { Text($0.1).tag($0.0) }
                }
                .onChange(of: savedLanguage) { if s.listenLanguage != savedLanguage { s.listenLanguage = savedLanguage } }
                if Voice.canHearTwo {
                    Picker("Another language you speak", selection: $s.otherLanguage) {
                        Text("None").tag("")
                        ForEach(s.languages, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .onAppear { s.lookAtOther() }
                    if s.otherFiles == .canGet {
                        HStack {
                            Text(s.otherFailed ? "That didn’t work. Check your internet connection and try again." : "macOS still needs its speech files.").font(.callout).fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            if s.gettingOther { ProgressView().controlSize(.small) } else { Button("Download") { s.getOther() } }
                        }
                    }
                    if !s.otherLanguage.isEmpty { note("LordMouse listens for both on this Mac, and goes by the one that makes more sense. It uses a little more power. Calling it by name works in the first one.") }
                }
                OwnKeyRows(s: s)
                TextField("Names to expect", text: $s.expected, prompt: Text(verbatim: "Zendry, Priya, Figma"), axis: .vertical).lineLimit(1...4)
                note("Names it keeps getting wrong, with commas between them. If you use a cloud AI, they go to it with what you say.")
                Toggle("Keep listening after I let go", isOn: $s.keepsListening)
                note("Hold the shortcut once, and a conversation begins. It doesn’t end by itself: press the shortcut again or Esc.")
                Toggle("Tell when people talk to each other", isOn: $s.tellsPeople)
                note("In a conversation, LordMouse leaves alone what sounds like it was for somebody else, and asks when it isn’t sure. It works in English.")
                Toggle("Play responses out loud", isOn: $s.speaks)
                note("Reads every response to you as soon as it’s there, also that something was done. What an AI agent asked for isn’t read out. Off, it still answers out loud in a conversation. The loudspeaker beside a response plays it at any time.")
                Picker("Voice", selection: $s.voice) {
                    Text(Self.readAndSpeak ? "The one in Read & Speak settings" : "The one in Spoken Content settings").tag("")
                    ForEach(s.voices, id: \.0) { Text($0.1).tag($0.0) }
                }
                if !s.voice.isEmpty {
                    LabeledContent("Speed") {
                        HStack { Slider(value: $s.voiceSpeed, in: 0.2...0.8); Button("Try it") { Task { await m.mouth.say("Okay, I pressed Send.") } } }
                    }
                } else if s.speaks {
                    HStack {
                        note(Self.readAndSpeak ? "Its speed comes from Read & Speak in System Settings too." : "Its speed comes from Spoken Content in System Settings too.")
                        Button("Try it") { Task { await m.mouth.say("Okay, I pressed Send.") } }
                    }
                }
                LabeledContent("Conversation") {
                    Button(m.talking ? "End conversation" : "Start a conversation") { if m.talking { m.endTalking() } else { m.startTalking() } }
                }
                note("Talk back and forth hands-free: pause when you’re done, LordMouse answers out loud, then listens again. Talk any time, also while it works: “stop” stops it. Say “that’s all” or press Esc to end.")
                Toggle("Call it by name", isOn: $s.wake)
                if s.wake {
                    HStack {
                        TextField("Name", text: $s.wakeName, prompt: Text(verbatim: "LordMouse"))
                        Button("Try It") { m.showVoiceStep(name: true) }
                    }
                }
                note(s.wake ? "Say “\(Wake.phrase), open Safari”, or just “\(Wake.phrase)” to start a conversation. The microphone stays on while this is on, and macOS shows its orange dot. Until it hears its name, everything is checked on this Mac and never kept or sent."
                            : "Start requests by voice without the shortcut. Off: the microphone is only used while you hold the shortcut or talk.")
            }
            LiveSection(m: m)
        }.formStyle(.grouped)
    }

    var control: some View {
        Form {
            Section("Pressing buttons") { PressRow(m: m, c: m.check) }
            Section("Ask me first") {
                Picker("Ask before", selection: $s.ask) { ForEach(Policy.Ask.allCases, id: \.self) { Text($0.label).tag($0) } }
                note(askNote)
                note("Whatever you pick, it asks before paying or buying, and never uses Force Quit or types in password fields.")
            }
            Section("Pace") {
                Picker("Action speed", selection: $s.pace) { ForEach(Policy.Pace.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                note("Deliberate leaves time to watch each step. Fast doesn’t wait between steps.")
                Stepper("At most \(s.maxSteps) steps per request", value: $s.maxSteps, in: 5...150, step: 5)
                note("For a cloud AI: it stops after this many steps, so a confused task can’t run on and on.")
            }
            Section("Scrolling") {
                Picker("“Scroll down” goes", selection: $s.scrollBy) { ForEach(Preferences.ScrollBy.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                Picker("“Keep scrolling” is", selection: $s.scrollSpeed) { ForEach(Preferences.ScrollSpeed.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
            }
            Section("Websites") {
                Toggle("Go back to a website that is open already", isOn: $s.reusesTabs)
                note("“Open YouTube” goes to the tab that has it, instead of opening it again. Private windows are never looked at.")
            }
            Section("New files") {
                Toggle("Tell the AI about files a task makes", isOn: $s.tellsOfFiles)
                note("So it knows that a download or a save worked. It gets the names of new files in Downloads, Documents, Desktop and Pictures, never what is in them. macOS asks you to allow each folder.")
            }
            Section("When you use the Mac") {
                Toggle("Work behind my other windows", isOn: $s.behind)
                note("LordMouse does its task in one app while you use another. It asks before a step that needs that app in front.")
                Picker("If you use the mouse or keyboard while it works", selection: $s.touch) { ForEach(Policy.Touch.allCases, id: \.self) { Text($0.label).tag($0) } }
                Toggle("Steady a shaky pointer", isOn: $s.steady)
                note("For a shaky hand, or a pointer you move with your head or eyes: stray clicks and nudges of the wheel don’t pause LordMouse. Esc and “stop” always work.")
                note("Or press Pause, or hold the shortcut and say “wait”. Say “carry on” to go again.")
            }
        }.formStyle(.grouped)
    }

    var apps: some View {
        Form {
            Section {
                Picker("Works in", selection: $s.onlyListed) { Text("Every app except these").tag(false); Text("Only these apps").tag(true) }.pickerStyle(.radioGroup)
                let all = s.onlyListed ? s.allowedApps : s.blockedApps
                // Password apps that aren't installed stay on the list without cluttering it.
                let list = all.filter { !Policy.passwordApps.contains($0) || SettingsModel.installed($0) }
                if list.isEmpty { note(s.onlyListed ? "No apps yet, so LordMouse works nowhere. Add some." : "No apps. LordMouse can work in any app you allowed in System Settings.") }
                ForEach(list, id: \.self) { id in
                    HStack {
                        Image(nsImage: SettingsModel.appIcon(id)).resizable().frame(width: 20, height: 20)
                        Text(SettingsModel.appName(id))
                        if Policy.passwordApps.contains(id) { Text("Password app").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Button("Remove") { if s.onlyListed { s.allowedApps.removeAll { $0 == id } } else { s.blockedApps.removeAll { $0 == id } } }
                    }
                }
                HStack {
                    Menu("Add an open app") {
                        ForEach(s.runningApps.filter { !all.contains($0.0) }, id: \.0) { app in Button(app.1) { add(app.0) } }
                    }.fixedSize()
                    Button("Choose…") { if let id = s.chooseApp() { add(id) } }
                }
            } header: { Text("Apps") } footer: {
                note(s.onlyListed ? "LordMouse won’t open or use any other app." : "LordMouse won’t open or use these, or send what’s in them to an AI. Password managers are on the list from the start, including ones you install later.")
            }
            Section {
                ForEach(s.blockedSites, id: \.self) { d in
                    HStack { Text(d); Spacer(); Button("Remove") { s.blockedSites.removeAll { $0 == d } } }
                }
                HStack {
                    TextField("Website", text: $s.newSite, prompt: Text("bank.com")).onSubmit { s.addSite() }
                    Button("Add") { s.addSite() }.disabled(s.newSite.isEmpty)
                }
            } header: { Text("Websites it stays out of") } footer: {
                note("In any browser, including every page under that address. Good for your bank, email or work tools.")
            }
        }.formStyle(.grouped)
    }
    var profileNote: LocalizedStringKey {
        switch s.profile {
        case .privately: "Private: Apple Intelligence on this Mac. Nothing you ask or see leaves it."
        case .balanced: "Balanced: \(s.provider.shortLabel) reads the names and text in the window for longer tasks. No pictures."
        case .best: "Best: \(s.provider.shortLabel) also sees a picture of the window and thinks harder. Slower, costs more."
        case .custom: "Custom: you’ve changed the AI settings yourself."
        }
    }
    var askNote: LocalizedStringKey {
        switch s.ask {
        case .risky: "Asks before anything hard to undo: deleting, sending, buying, quitting, or typing words you didn’t say."
        case .everything: "Asks before every click, key and word. Slow, but you see everything first."
        case .sending: "Asks before paying or buying, before sending, posting, sharing or calling, and before going to a web address you didn’t give. It follows links on pages, deletes, closes, quits and shuts down as soon as it gets there, so unsaved work can be lost. It goes by the name of what it presses, so a button that only says “OK” isn’t noticed."
        case .never: "Asks before paying or buying, and before nothing else. It sends, deletes, closes, quits and shuts down as soon as it gets there, so unsaved work can be lost. It goes by the name of what it presses, so a payment behind a button that only says “Confirm” isn’t noticed."
        }
    }
    func add(_ id: String) {
        if s.onlyListed { if !s.allowedApps.contains(id) { s.allowedApps.append(id) } } else if !s.blockedApps.contains(id) { s.blockedApps.append(id) }
    }

    var ai: some View {
        Form {
            Section("AI") {
                Picker("Use", selection: $s.provider) {
                    Text(Cloud.Provider.onDevice.label).tag(Cloud.Provider.onDevice)
                    ForEach(Cloud.Provider.Group.allCases, id: \.self) { g in
                        Section(g.label) { ForEach(Cloud.Provider.allCases.filter { $0.group == g }, id: \.self) { Text($0.label).tag($0) } }
                    }
                }
                if s.provider == .onDevice {
                    if let p = Brain.problem {
                        note(verbatim: p.text + " " + String(localized: "Without an AI, LordMouse still does exact requests like “press Send” or “open Safari”. For everything else, pick a cloud AI, or Ollama or LM Studio to keep it on this Mac."))
                    } else {
                        if let t = OwnKey.goesOut { note(verbatim: t) } else { note("Apple Intelligence understands requests on this Mac, so they never leave it. Pick a cloud AI for longer, multi-step tasks.") }
                    }
                } else {
                    if s.provider == .claudeCode { ClaudePlanSteps(plan: s.plan).ring(s.fix == .program) }
                    if s.provider == .codex { CodexPlanSteps(plan: s.codexPlan).ring(s.fix == .program) }
                    help(.program)
                    if let t = s.provider.setupNote { note(verbatim: t) }
                    if s.provider.needsKey || s.provider.optionalKey {
                        LabeledContent(s.provider.needsKey ? "API key" : "API key (if it needs one)") {
                            if s.hasKey {
                                HStack { Text("Saved in your keychain").foregroundStyle(.secondary); Spacer(); Button("Remove") { s.removeKey() } }
                            } else {
                                HStack {
                                    SecureField("Paste your key", text: $s.key).focused($box, equals: .key).onSubmit { s.saveKey() }.ring(s.fix == .key)
                                    Button("Save") { s.saveKey() }.disabled(s.key.isEmpty)
                                }
                            }
                        }
                        help(.key)
                        if let page = s.provider.keyPage, !s.hasKey {
                            if s.provider.group == .cloud { Link("Get your \(s.provider.shortLabel) key…", destination: page).font(.callout) }
                            else { Link("How to set up \(s.provider.shortLabel)…", destination: page).font(.callout) }
                        }
                    }
                    if s.provider.group != .cloud || !s.provider.runsProgram && !s.address.isEmpty && s.address != s.provider.defaultURL || s.fix == .address {
                        TextField("Address", text: $s.address, prompt: Text("http://127.0.0.1:1234/v1")).focused($box, equals: .address).ring(s.fix == .address)
                        help(.address)
                    }
                    LabeledContent("Model") {
                        HStack {
                            TextField("", text: $s.model, prompt: s.models.first.map { Text(verbatim: $0) } ?? Text("model name")).labelsHidden().focused($box, equals: .model)
                            if !s.models.isEmpty {
                                Menu("Choose") { ForEach(s.models, id: \.self) { id in Button(id) { s.model = id } } }.fixedSize()
                            }
                        }.ring(s.fix == .model)
                    }
                    help(.model)
                    HStack {
                        Button(s.checking ? "Checking…" : "Check connection") { s.test() }.disabled(s.checking || (s.provider.needsKey && !s.hasKey))
                        if let c = s.check { Text(c).font(.callout).foregroundStyle(s.checkOK ? .green : .red).fixedSize(horizontal: false, vertical: true) }
                    }
                    if s.provider == .claudeCode { note("default leaves the model to your plan. opus, sonnet and haiku always mean the newest of each.") }
                    if s.provider == .codex { note("default leaves the model to your plan. Check connection lists the models your plan offers.") }
                    note(verbatim: s.provider.sentNote)
                }
                if s.provider != .claudeCode {
                    HStack {
                        note("Have Claude Pro or Max? LordMouse can think with it through Claude Code. No API key, nothing to pay per request.")
                        Spacer()
                        Button("Use my Claude plan") { s.provider = .claudeCode }.fixedSize()
                    }
                }
                if s.provider != .codex {
                    HStack {
                        note("Have a ChatGPT plan? LordMouse can think with it through Codex. No API key, nothing to pay per request.")
                        Spacer()
                        Button("Use my ChatGPT plan") { s.provider = .codex }.fixedSize()
                    }
                }
            }
            Section("Seeing") {
                Toggle("Let it see the screen", isOn: $s.sees)
                if (s.sees || s.reads) && !s.seen {
                    HStack {
                        note("macOS needs your OK: turn on LordMouse under Screen & System Audio Recording.")
                        Button("Open Settings…") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) }
                    }
                } else if s.provider != .onDevice { note("Off: the AI gets the names and text of things in the window. On: also a picture of the front window, while a task runs. Password fields are blacked out, and there’s no picture while you type a password.") }
                if s.provider != .onDevice {
                    Toggle("Send the whole screen", isOn: $s.seesWhole).disabled(!s.sees)
                    note("The AI gets the whole screen instead of the window, so also other apps, messages and notifications on it. Password apps and the apps and websites you put off limits are left out. Bigger pictures can cost more.")
                }
                Toggle("Read words in pictures", isOn: $s.reads)
                if s.provider == .onDevice { note("For games, drawings and remote desktops, which don’t name their buttons: LordMouse reads the words in a picture of the front window, on this Mac, and normally asks before it clicks one. The picture is never saved or sent.") }
                else { note("For games, drawings and remote desktops, which don’t name their buttons: LordMouse reads the words in a picture of the front window, on this Mac, and normally asks before it clicks one. The AI gets the words, like other text in the window, but no picture for this.") }
                SightNote()
            }
            if s.provider != .onDevice {
                Section("Thinking") {
                    Picker("Think", selection: $s.effort) { ForEach(Cloud.Effort.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                    note("Quick answers fastest. Thorough takes longer and costs more, and helps with hard tasks. Used by Claude and OpenAI’s reasoning models.")
                    Picker("If it fails, use", selection: $s.backup) {
                        Text("Nothing else").tag(Cloud.Provider.onDevice)
                        ForEach(Cloud.Provider.allCases.filter { $0 != .onDevice && $0 != s.provider }, id: \.self) { p in
                            Text(Preferences.cloud(p) == nil ? String(localized: "\(p.label) (not set up)") : p.label).tag(p)
                        }
                    }
                    if s.backup != .onDevice, Preferences.cloud(s.backup) == nil { note("Set up \(s.backup.shortLabel) first: pick it above, add its key and model, then switch back.") }
                    Toggle("Follow-ups carry on from the last request", isOn: $s.followUps)
                    note("Within two minutes, in the same app: “now the next one” knows what “one” means.")
                }
                Section("Cost") {
                    Text(s.spent).fixedSize(horizontal: false, vertical: true)
                    if Preferences.isRemote(s.provider), !s.knowsPrice {
                        LabeledContent("Price per million tokens") {
                            HStack {
                                // Labels beside the fields, so a longer word than "In" doesn't squeeze the field.
                                Text("In"); TextField("In", text: $s.priceIn, prompt: Text("in $")).labelsHidden().frame(width: 70)
                                Text("Out"); TextField("Out", text: $s.priceOut, prompt: Text("out $")).labelsHidden().frame(width: 70)
                                Button("Save") { s.savePrice() }.disabled(SettingsModel.amount(s.priceIn) == nil || SettingsModel.amount(s.priceOut) == nil)
                            }
                        }
                        note("LordMouse doesn’t know \(s.provider.shortLabel)’s price for this model. Enter it from their pricing page to see costs and use a limit.")
                    }
                    Toggle("Monthly limit", isOn: $s.capOn)
                    if s.capOn {
                        LabeledContent("Stop at") {
                            HStack { TextField("", value: $s.cap, format: .currency(code: "USD")).labelsHidden().frame(width: 90); Text("a month").foregroundStyle(.secondary) }
                        }
                        note("When it’s reached, LordMouse stops using the cloud AI until next month. Simple commands still work.")
                    }
                }
            }
        }.formStyle(.grouped)
        .task { if let f = s.fix { try? await Task.sleep(for: .milliseconds(300)); box = f } }
    }

    var memory: some View {
        Form {
            Section {
                TextEditor(text: $s.instructions).font(.body).frame(minHeight: 70).scrollContentBackground(.hidden)
                    .overlay(alignment: .topLeading) { if s.instructions.isEmpty { Text("Like: I write in British English. My manager is Priya.").foregroundStyle(.tertiary).padding(.leading, 5).allowsHitTesting(false) } }
            } header: { Text("Always keep in mind") } footer: {
                note("Sent with every request that goes to a cloud AI, so it can follow it.")
            }
            Section {
                if s.notes.isEmpty { note("Nothing yet. Say or type “remember that …”, or “in this app, remember that …”.") }
                ForEach(s.notes) { n in NoteRow(note: n) { s.notes = Memory.notes } }
                AddNote { s.notes = Memory.notes }
                if !s.notes.isEmpty || !s.instructions.isEmpty {
                    Button("Reset memory…", role: .destructive) {
                        let a = NSAlert(); a.messageText = String(localized: "Forget everything?"); a.informativeText = String(localized: "This clears what you asked LordMouse to remember and your instructions. It can’t be undone.")
                        a.addButton(withTitle: String(localized: "Forget Everything")); a.addButton(withTitle: String(localized: "Cancel"))
                        if a.runModal() == .alertFirstButtonReturn { Memory.reset(); m.forgetRecent(); s.notes = []; s.instructions = "" }
                    }
                }
            } header: { Text("Remembered") } footer: {
                note("Kept on this Mac. If you use a cloud AI, these go to it with your requests. One for a single app goes only with requests in that app.")
            }
            Section {
                Toggle("Let the AI look up past tasks", isOn: $s.pastTasks)
                note("For “do that again” or “the same as last week”. If you use a cloud AI, the past requests it finds go to it, with the website they ended on and the files they made. So do up to three older ones that look like what you ask, and quick commands like “pause the song”. Only the AI you had chosen at the time gets them.")
                Picker("Keep history", selection: Binding(get: { s.keepDays }, set: { s.keep(history: $0) })) {
                    Text("Off").tag(0); Text("A day").tag(1); Text("A week").tag(7); Text("A month").tag(30); Text("A year").tag(365)
                }.asksToDelete($s.fewerHistory) { s.keepDays = $0 }
                note("Requests with a password or a code in them, and what you do in a private window, are kept without their words.")
                HStack {
                    Button("Open History…") { m.showHistory() }
                    Button("Clear History…", role: .destructive) { m.askToClearHistory() }
                }
            } header: { Text("History") } footer: {
                note("What you asked and what happened. The file stays on this Mac. If you use a cloud AI, your last few requests go to it with the next one, so it can follow “now the next one”.")
            }
            Section {
                Toggle("Remember what I see", isOn: $s.recall)
                if s.recall {
                    Picker("Keep for", selection: Binding(get: { s.recallDays }, set: { s.keep(recall: $0) })) { Text("A day").tag(1); Text("Three days").tag(3); Text("A week").tag(7); Text("A month").tag(30) }
                        .asksToDelete($s.fewerRecall) { s.recallDays = $0 }
                    note("A dot on LordMouse’s icon in the menu bar shows that it’s on. Windows with a password field are left out too. What is saved is locked with a key in your Keychain, and takes 1 GB at most.")
                }
                if s.recall || s.recallKept { RecallButtons(search: { m.showRecall() }, on: s.recall) }
            } header: { Text("Screen memory") } footer: {
                note(s.recall ? "Every few seconds LordMouse saves the words in the window you’re using, never pictures, on this Mac. Not from password apps, private browser windows, browsers whose private windows it can’t tell apart (like Arc), or the apps and sites you blocked. Search it, or ask “what was that article about solar panels?”. When you use a cloud AI, the matching words go to it to answer."
                              : "Find things again by the words you saw: “that recipe I looked at on Sunday”. Off unless you turn it on.")
            }
        }.formStyle(.grouped)
        .onAppear { s.notes = Memory.notes; s.spent = Spend.summary() }
        .task { s.recallKept = await Task.detached { !Recall.shared.isEmpty }.value }      // off, what was saved can still be searched and deleted
    }

    var connections: some View {
        Form {
            Section {
                Toggle("Control from your phone", isOn: $s.phone)
                if s.phone {
                    HStack(alignment: .top, spacing: 16) {
                        if let img = s.phoneCode {
                            Image(nsImage: img).interpolation(.none).resizable().frame(width: 150, height: 150)
                                .padding(8).background(.white, in: RoundedRectangle(cornerRadius: 10))
                                .accessibilityLabel("Code to scan with your phone")
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Scan this with your phone’s camera.").font(.headline)
                            note("It opens LordMouse Remote in your phone’s browser. Works on iPhone and Android, from anywhere. To keep it on an iPhone’s Home Screen, tap Share, then Add to Home Screen. Open it there, press Copy Link here, and paste the link into it once.")
                            Text(m.phoneLink == .ready ? "Ready" : m.phoneLink == .connecting ? "Connecting…" : m.phoneLink == .unreadable ? "Can’t read the code" : "Off")
                                .font(.callout).foregroundStyle(m.phoneLink == .ready ? .green : .secondary)
                            Button("Copy Link") {
                                // With Universal Clipboard this lands on your iPhone, for the app's Paste button.
                                // Marked as a secret, so clipboard managers don't keep it.
                                guard let p = Relay.pairing() else { return }
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(Relay.link(p, name: SettingsModel.macName).absoluteString, forType: .string)
                                NSPasteboard.general.setString("", forType: .init("org.nspasteboard.ConcealedType"))
                            }.disabled(s.phoneCode == nil)
                        }
                    }
                    if m.phoneLink == .unreadable { warning("Your Keychain doesn’t let LordMouse read its code just now, so your phones can’t connect. They stay paired. If macOS asks whether LordMouse may use the Keychain, choose Allow.") }
                    if let name = m.phoneWaits { note("“\(name)” asks to control this Mac. LordMouse shows you the question as soon as it’s free.") }
                    ForEach(s.phones) { p in
                        HStack {
                            Image(systemName: "iphone")
                            VStack(alignment: .leading) {
                                Text(p.name)
                                Text(verbatim: p.seen.map { String(localized: "Last used \($0.formatted(.relative(presentation: .named)))") } ?? String(localized: "Paired")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Remove") { Relay.forget(p.id) }
                        }
                    }
                    if s.oldCode {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("An earlier version made this code. Make a new one, so that nobody can use a photo of it to pose as this Mac.")
                                Text("Your phones will need to scan the new one.").foregroundStyle(.secondary)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    }
                    Button("Make a New Code…") { s.newCode() }
                }
            } header: { Text("Your phone") } footer: {
                note(s.phone ? "Your phone and this Mac talk through lordmouse.com, sealed so that only they can read it. You approve each phone on this Mac, and anything risky still asks first."
                             : "Ask LordMouse to do things on this Mac from your phone. Off unless you turn it on.")
            }
            .onReceive(NotificationCenter.default.publisher(for: .phonesChanged)) { _ in s.phones = Relay.phones }
            .onChange(of: m.phoneLink) { if m.phoneLink == .ready, s.phoneCode == nil { s.showCode() } }
            Section {
                Toggle("Let AI agents use LordMouse", isOn: $s.agents).onChange(of: s.agents) { m.updateBridge() }
                if s.agents {
                    if m.agentsProblem { warning("AI agents can’t connect right now. Turn this off and on again.") }
                    ForEach(Connect.Client.allCases) { c in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.title)
                                if links.keyless.contains(c) { note("Connect again, so LordMouse can tell it’s really \(c.title).") }
                            }
                            Spacer()
                            if links.busy.contains(c) { ProgressView().controlSize(.small) }
                            if links.linked.contains(c) {
                                Label("Connected", systemImage: "checkmark.circle.fill").labelStyle(.titleAndIcon).foregroundStyle(.green).font(.callout)
                                if links.keyless.contains(c) { Button("Connect Again") { links.change(c, true, helper: s.helper) }.disabled(links.busy.contains(c)) }
                                Button("Remove") { links.change(c, false, helper: s.helper) }.disabled(links.busy.contains(c))
                            } else if Connect.installed(c) {
                                Button("Connect") { links.change(c, true, helper: s.helper) }.disabled(links.busy.contains(c))
                            } else {
                                Text("Not on this Mac").foregroundStyle(.secondary).font(.callout)
                            }
                        }
                    }
                    if let t = links.note { note(verbatim: t) }
                    if let t = links.lost { note(verbatim: t) }
                    DisclosureGroup("Another app, or by hand") {
                        note("Any app that runs MCP servers can use LordMouse. Give it this command:")
                        HStack {
                            Text(s.helper).font(.system(.callout, design: .monospaced)).textSelection(.enabled).lineLimit(3)
                            Spacer()
                            Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s.helper, forType: .string) }
                        }
                        note("For Claude Code in Terminal:")
                        HStack {
                            Text(s.command).font(.system(.callout, design: .monospaced)).textSelection(.enabled).lineLimit(3)
                            Spacer()
                            Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s.command, forType: .string) }
                        }
                    }
                }
            } header: { Text("AI agents") } footer: {
                note(s.agents ? "LordMouse asks you before each new session. After that, “Ask me first” in Settings > Control applies. Agents can look, do, wait for things, and stop what they started."
                              : "Lets Claude Code, Codex, Cursor and other AI apps on this Mac ask LordMouse to look at and use your apps. Off unless you turn it on.")
            }
            Section("Terminal") {
                note("Use LordMouse from Terminal and scripts, like lordmouse \"turn on dark mode\" or lordmouse doctor. Add the command once by pasting this in Terminal:")
                HStack {
                    Text(s.install).font(.system(.callout, design: .monospaced)).textSelection(.enabled).lineLimit(3)
                    Spacer()
                    Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s.install, forType: .string) }
                }
                note("It needs “Let AI agents use LordMouse” on, and asks you before each run.")
            }
            Section("Links") {
                Toggle("Links can run requests without asking", isOn: $s.freeLinks)
                note("Shortcuts, Raycast, Alfred or a Stream Deck can open lordmouse://do?request=… or lordmouse://run?workflow=…. Off: LordMouse shows you the request and asks first, so a website can’t make it do things.")
            }
        }.formStyle(.grouped)
        // The person looks at their phones: what waited for that goes on. Not each time the window comes to the front again, which it does
        // after every question, also macOS' own about the Keychain: a no would bring that one up again.
        .onAppear { m.door.looked() }
    }

    var privacy: some View {
        Form {
            Section("Screenshots and shared screens") {
                Toggle("Show LordMouse in them", isOn: $s.showInCapture)
                note("Off: the bar, rings and notes are left out where macOS allows it. On macOS 15 and later, some apps that record or share the screen can still show them.")
            }
            Section("Updates") {
                Toggle("Check for updates automatically", isOn: Binding(get: { Update.automatic == true }, set: { Update.automatic = $0 }))
                note("Once a day LordMouse asks GitHub whether there’s a newer version, and tells you. It installs only versions signed by its developer.")
            }
            Section("Help LordMouse grow") {
                Toggle("Share anonymous usage counts", isOn: Binding(get: { m.sharing == true }, set: { m.share($0) }))
                note("Once a day: a random ID, the app and macOS versions, your language, which kind of AI you use, which options are on, days since you began sharing, and how many requests worked, failed or asked first. Never what you say, type or see, which apps you use, or your AI key or model. The server works out your country from the connection and doesn’t keep the address.")
                Link("See the totals at lordmouse.com/stats", destination: URL(string: "https://lordmouse.com/stats")!).font(.callout)
                if m.sharing == true {
                    DisclosureGroup("Exactly what’s sent") {
                        Text(Usage.preview(version: Model.version)).font(.system(.caption, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }.font(.callout)
                }
            }
        }.formStyle(.grouped)
    }

    func warning(_ t: LocalizedStringKey) -> some View {
        Label { Text(t).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
    }
    /// macOS 26 gave the page Spoken Content another name.
    static var readAndSpeak: Bool { if #available(macOS 26, *) { true } else { false } }
    func note(_ t: LocalizedStringKey) -> some View { Text(t).modifier(Small()) }
    func note(verbatim t: String) -> some View { Text(verbatim: t).modifier(Small()) }
}
