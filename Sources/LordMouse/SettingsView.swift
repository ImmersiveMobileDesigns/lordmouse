import AppKit
import LordMouseCore
import ServiceManagement
import SwiftUI
import CoreImage.CIFilterBuiltins

/// What the Settings window edits. Saved as soon as it changes; keys go to the keychain.
@MainActor final class SettingsModel: ObservableObject {
    @Published var provider = Preferences.provider { didSet { Preferences.provider = provider; load() } }
    @Published var model = "" { didSet { Preferences.setModel(model, provider) } }
    @Published var address = "" { didSet { Preferences.setAddress(address, provider) } }
    @Published var key = ""
    @Published var hasKey = false
    @Published var models: [String] = []
    @Published var check: String?
    @Published var checkOK = false
    @Published var checking = false
    @Published var sees = Preferences.sees { didSet { Preferences.sees = sees; if sees, !Eyes.allowed { Eyes.ask() }; seen = Eyes.allowed } }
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
    @Published var cap = Spend.cap > 0 ? Spend.cap : 10 { didSet { if capOn { Spend.cap = cap } } }
    @Published var priceIn = ""
    @Published var priceOut = ""
    @Published var spent = Spend.summary()
    @Published var listenLanguage = Preferences.listenLanguage { didSet { Preferences.listenLanguage = listenLanguage; voices = Mouth.voices(for: speechCode) } }
    @Published var languages: [(String, String)] = []
    @Published var voice = Preferences.voice { didSet { Preferences.voice = voice } }
    @Published var voices: [(String, String)] = []
    @Published var voiceSpeed = Preferences.voiceSpeed { didSet { Preferences.voiceSpeed = voiceSpeed } }
    @Published var instructions = Memory.instructions { didSet { Memory.instructions = instructions } }
    @Published var notes = Memory.notes
    @Published var keepDays = History.keepDays { didSet { History.keepDays = keepDays } }
    @Published var recall = Recall.on { didSet { Recall.on = recall; if !recall { Recall.pausedUntil = nil } } }
    @Published var recallDays = Recall.keepDays { didSet { Recall.keepDays = recallDays } }
    @Published var wake = Model.wakeOn { didSet { Model.wakeOn = wake; NotificationCenter.default.post(name: .wakeChanged, object: nil) } }
    @Published var wakePhrase = UserDefaults.standard.string(forKey: "wake.phrase") ?? "" { didSet { Wake.phrase = wakePhrase } }
    @Published var panelSize = UserDefaults.standard.integer(forKey: "panel.size") { didSet { UserDefaults.standard.set(panelSize, forKey: "panel.size") } }
    @Published var panelScreen = UserDefaults.standard.string(forKey: "panel.screen") ?? "mouse" { didSet { UserDefaults.standard.set(panelScreen, forKey: "panel.screen") } }
    @Published var dock = UserDefaults.standard.bool(forKey: "dock") { didSet { UserDefaults.standard.set(dock, forKey: "dock"); NotificationCenter.default.post(name: .dockChanged, object: nil) } }
    @Published var showClicks = UserDefaults.standard.object(forKey: "showClicks") as? Bool ?? true { didSet { UserDefaults.standard.set(showClicks, forKey: "showClicks") } }
    @Published var freeLinks = UserDefaults.standard.bool(forKey: "links.free") { didSet { UserDefaults.standard.set(freeLinks, forKey: "links.free") } }
    @Published var phone = Relay.on { didSet { Relay.on = phone; NotificationCenter.default.post(name: .phoneChanged, object: nil); if phone { phoneCode = Self.qr() } } }
    @Published var phones = Relay.phones
    @Published var phoneCode: NSImage? = Relay.on ? SettingsModel.qr() : nil
    static var macName: String { Host.current().localizedName ?? "your Mac" }
    /// The pairing code as a QR code. Its secrets are after the #, so they never reach a server.
    static func qr() -> NSImage? {
        let url = Relay.link(Relay.pairing(), name: macName).absoluteString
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
        Relay.renew(); phoneCode = Self.qr()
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
        if provider == .onDevice { return sees ? .custom : .privately }
        if !sees, effort == .low { return .balanced }
        if sees, effort == .high { return .best }
        return .custom
    }
    func apply(_ p: Profile) {
        switch p {
        case .privately: provider = .onDevice; sees = false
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
        guard let i = Double(priceIn), let o = Double(priceOut) else { return }
        Spend.setPrice(.init(input: i, output: o), provider, model); spent = Spend.summary()
    }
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

    init() { load() }

    func load() {
        model = Preferences.model(provider); address = Preferences.address(provider)
        if let p = Spend.custom[provider.rawValue + "/" + model] { priceIn = String(p.input); priceOut = String(p.output) } else { priceIn = ""; priceOut = "" }
        key = ""; hasKey = !Keys.get(provider).isEmpty; check = nil
        models = provider == .claude ? ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5", "claude-fable-5-2"] : []
    }

    func saveKey() {
        guard !key.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        Keys.set(key, for: provider); key = ""; hasKey = true; test()
    }
    func removeKey() { Keys.set("", for: provider); hasKey = false; check = nil }

    /// Asks the provider which models this key can use. Proves the key and address work.
    func test() {
        let c = Cloud(.init(provider: provider, model: model, baseURL: address, key: Keys.get(provider)))
        checking = true; check = nil
        Task {
            do {
                let found = try await c.models()
                let useful = provider == .claude ? found.filter { $0.hasPrefix("claude-") } : found
                if !useful.isEmpty { models = useful }
                if model.isEmpty, let first = useful.first { model = first }
                check = String(localized: "Works. \(useful.count) models available."); checkOK = true
            } catch { check = error.localizedDescription; checkOK = false }
            checking = false
        }
    }
    var helper: String { Bundle.main.bundlePath + "/Contents/MacOS/lordmouse-mcp" }
    var command: String { Connect.claudeCommand(helper: helper) }
    var install: String { "sudo mkdir -p /usr/local/bin && sudo ln -sf \"\(helper)\" /usr/local/bin/lordmouse" }
    @Published var linked = Set(Connect.Client.allCases.filter(Connect.connected))
    @Published var linkNote: String?
    func link(_ c: Connect.Client, _ on: Bool) {
        linkNote = nil
        do {
            if on { try Connect.connect(c, helper: helper) } else { try Connect.disconnect(c) }
            linked = Set(Connect.Client.allCases.filter(Connect.connected))
            linkNote = on ? String(localized: "Added LordMouse to \(c.title). \(c.nextStep)") : String(localized: "Took LordMouse out of \(c.title).")
        } catch { linkNote = error.localizedDescription }
    }
}

struct SettingsView: View {
    @ObservedObject var m: Model
    @ObservedObject var s: SettingsModel
    @State var tab = 0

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
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in s.seen = Eyes.allowed }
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
                Toggle("Show where it clicks", isOn: $s.showClicks)
                Toggle("Show LordMouse in the Dock", isOn: $s.dock)
            }
            Section("Talking") {
                Picker("Listen in", selection: $s.listenLanguage) {
                    Text("The Mac’s language").tag("")
                    ForEach(s.languages, id: \.0) { Text($0.1).tag($0.0) }
                }
                Toggle("Say answers out loud", isOn: $s.speaks)
                Picker("Voice", selection: $s.voice) {
                    Text("The one in Spoken Content settings").tag("")
                    ForEach(s.voices, id: \.0) { Text($0.1).tag($0.0) }
                }
                if !s.voice.isEmpty {
                    LabeledContent("Speed") {
                        HStack { Slider(value: $s.voiceSpeed, in: 0.2...0.8); Button("Try it") { Task { await m.mouth.say("Okay, I pressed Send.") } } }
                    }
                }
                LabeledContent("Conversation") {
                    Button(m.talking ? "End conversation" : "Start a conversation") { if m.talking { m.endTalking() } else { m.startTalking() } }
                }
                note("Talk back and forth hands-free: pause when you’re done, LordMouse answers out loud, then listens again. Say “stop” or press Esc to end.")
                Toggle("Listen for a wake phrase", isOn: $s.wake)
                if s.wake {
                    TextField("Wake phrase", text: $s.wakePhrase, prompt: Text("Hey LordMouse"))
                }
                note(s.wake ? "Say “\(s.wakePhrase.isEmpty ? "Hey LordMouse" : s.wakePhrase), open Safari”, or just the phrase to start a conversation. The microphone stays on while this is on, and macOS shows its orange dot. What it hears is checked on this Mac and never kept or sent."
                            : "Start requests by voice without the shortcut. Off: the microphone is only used while you hold the shortcut or talk.")
            }
        }.formStyle(.grouped)
    }

    var control: some View {
        Form {
            Section("Ask me first") {
                Picker("Ask before", selection: $s.ask) { ForEach(Policy.Ask.allCases, id: \.self) { Text($0.label).tag($0) } }
                note(askNote)
                note("Locking the screen, logging out and Force Quit are never done, whatever you pick.")
            }
            Section("Pace") {
                Picker("Action speed", selection: $s.pace) { ForEach(Policy.Pace.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                note("Deliberate leaves time to watch each step. Fast doesn’t wait between steps.")
                Stepper("At most \(s.maxSteps) steps per request", value: $s.maxSteps, in: 5...150, step: 5)
                note("For a cloud AI: it stops after this many steps, so a confused task can’t run on and on.")
            }
            Section("When you use the Mac") {
                Picker("If you use the mouse or keyboard while it works", selection: $s.touch) { ForEach(Policy.Touch.allCases, id: \.self) { Text($0.label).tag($0) } }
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
        case .never: "Goes ahead without asking. Paying, quitting and closing still ask, always."
        }
    }
    func add(_ id: String) {
        if s.onlyListed { if !s.allowedApps.contains(id) { s.allowedApps.append(id) } } else if !s.blockedApps.contains(id) { s.blockedApps.append(id) }
    }

    var ai: some View {
        Form {
            Section("AI") {
                Picker("Use", selection: $s.provider) {
                    ForEach(Cloud.Provider.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if s.provider == .onDevice {
                    if let p = Brain.problem {
                        note(verbatim: p + " " + String(localized: "Without an AI, LordMouse still does exact requests like “press Send” or “open Safari”. For everything else, pick a cloud AI, or Ollama or LM Studio to keep it on this Mac."))
                    } else {
                        note("Apple Intelligence understands requests on this Mac, so they never leave it. Pick a cloud AI for longer, multi-step tasks.")
                    }
                } else {
                    if s.provider.needsKey {
                        LabeledContent("API key") {
                            if s.hasKey {
                                HStack { Text("Saved in your keychain").foregroundStyle(.secondary); Spacer(); Button("Remove") { s.removeKey() } }
                            } else {
                                HStack {
                                    SecureField("Paste your key", text: $s.key).onSubmit { s.saveKey() }
                                    Button("Save") { s.saveKey() }.disabled(s.key.isEmpty)
                                }
                            }
                        }
                        if let page = s.provider.keyPage, !s.hasKey { Link("Get a \(s.provider.shortLabel) key…", destination: page).font(.callout) }
                    }
                    if [.ollama, .custom].contains(s.provider) || !s.address.isEmpty && s.address != s.provider.defaultURL {
                        TextField("Address", text: $s.address, prompt: Text("http://127.0.0.1:1234/v1"))
                    }
                    LabeledContent("Model") {
                        HStack {
                            TextField("", text: $s.model, prompt: s.models.first.map { Text(verbatim: $0) } ?? Text("model name")).labelsHidden()
                            if !s.models.isEmpty {
                                Menu("Choose") { ForEach(s.models, id: \.self) { id in Button(id) { s.model = id } } }.fixedSize()
                            }
                        }
                    }
                    HStack {
                        Button(s.checking ? "Checking…" : "Check connection") { s.test() }.disabled(s.checking || (s.provider.needsKey && !s.hasKey))
                        if let c = s.check { Text(c).font(.callout).foregroundStyle(s.checkOK ? .green : .red).fixedSize(horizontal: false, vertical: true) }
                    }
                    note(verbatim: sentNote)
                }
            }
            Section("Seeing") {
                Toggle("Let it see the screen", isOn: $s.sees).disabled(s.provider == .onDevice)
                if s.provider == .onDevice { note("Needs a cloud AI that can read pictures.") }
                else if s.sees && !s.seen {
                    HStack {
                        note("macOS needs your OK: turn on LordMouse under Screen & System Audio Recording.")
                        Button("Open Settings…") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) }
                    }
                } else { note("Off: the AI gets the names and text of things in the window. On: also a picture of the front window, while a task runs. Password fields are blacked out, and there’s no picture while you type a password.") }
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
                    if s.provider.isRemote, !s.knowsPrice {
                        LabeledContent("Price per million tokens") {
                            HStack {
                                // Labels beside the fields, so a longer word than "In" doesn't squeeze the field.
                                Text("In"); TextField("In", text: $s.priceIn, prompt: Text("in $")).labelsHidden().frame(width: 70)
                                Text("Out"); TextField("Out", text: $s.priceOut, prompt: Text("out $")).labelsHidden().frame(width: 70)
                                Button("Save") { s.savePrice() }.disabled(Double(s.priceIn) == nil || Double(s.priceOut) == nil)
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
                ForEach(s.notes) { n in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.text)
                            Text(verbatim: (n.appName.map { String(localized: "In \($0)") } ?? String(localized: "Everywhere")) + " · " + n.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Forget") { Memory.forget(n.id); s.notes = Memory.notes }
                    }
                }
                if !s.notes.isEmpty || !s.instructions.isEmpty {
                    Button("Reset memory…", role: .destructive) {
                        let a = NSAlert(); a.messageText = String(localized: "Forget everything?"); a.informativeText = String(localized: "This clears what you asked LordMouse to remember and your instructions. It can’t be undone.")
                        a.addButton(withTitle: String(localized: "Forget Everything")); a.addButton(withTitle: String(localized: "Cancel"))
                        if a.runModal() == .alertFirstButtonReturn { Memory.reset(); s.notes = []; s.instructions = "" }
                    }
                }
            } header: { Text("Remembered") }
            Section {
                Picker("Keep history", selection: $s.keepDays) {
                    Text("Off").tag(0); Text("A day").tag(1); Text("A week").tag(7); Text("A month").tag(30); Text("A year").tag(365)
                }
                HStack {
                    Button("Open History…") { m.showHistory() }
                    Button("Clear History…", role: .destructive) {
                        let a = NSAlert(); a.messageText = String(localized: "Clear all history?"); a.informativeText = String(localized: "It can’t be undone.")
                        a.addButton(withTitle: String(localized: "Clear")); a.addButton(withTitle: String(localized: "Cancel"))
                        if a.runModal() == .alertFirstButtonReturn { History.shared.clear() }
                    }
                }
            } header: { Text("History") } footer: {
                note("What you asked and what happened, on this Mac only. Never sent anywhere.")
            }
            Section {
                Toggle("Remember what I see", isOn: $s.recall)
                if s.recall {
                    Picker("Keep for", selection: $s.recallDays) { Text("A day").tag(1); Text("Three days").tag(3); Text("A week").tag(7); Text("A month").tag(30) }
                    HStack {
                        Button("Search…") { m.showRecall() }
                        Button("Forget the Last Hour") { Recall.shared.forget(since: Date().addingTimeInterval(-3600)) }
                        Button("Delete All…", role: .destructive) {
                            let a = NSAlert(); a.messageText = String(localized: "Delete all of screen memory?"); a.informativeText = String(localized: "It can’t be undone.")
                            a.addButton(withTitle: String(localized: "Delete")); a.addButton(withTitle: String(localized: "Cancel"))
                            if a.runModal() == .alertFirstButtonReturn { Recall.shared.clear() }
                        }
                    }
                }
            } header: { Text("Screen memory") } footer: {
                note(s.recall ? "Every few seconds LordMouse saves the words in the window you’re using, never pictures, on this Mac only. Not from password apps, private browser windows, or the apps and sites you blocked. Search it, or ask “what was that article about solar panels?”. When you use a cloud AI, the matching words go to it to answer."
                              : "Find things again by the words you saw: “that recipe I looked at on Sunday”. Off unless you turn it on.")
            }
        }.formStyle(.grouped)
        .onAppear { s.notes = Memory.notes; s.spent = Spend.summary() }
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
                            note("It opens LordMouse Remote in your phone’s browser. On iPhone, tap Share then Add to Home Screen to keep it there. Works on iPhone and Android, from anywhere.")
                            Text(m.phoneLink == .ready ? "Ready" : m.phoneLink == .connecting ? "Connecting…" : "Off")
                                .font(.callout).foregroundStyle(m.phoneLink == .ready ? .green : .secondary)
                            Button("Copy Link") {
                                // With Universal Clipboard this lands on your iPhone, for the app's Paste button.
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(Relay.link(Relay.pairing(), name: SettingsModel.macName).absoluteString, forType: .string)
                            }
                        }
                    }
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
                    Button("Make a New Code…") { s.newCode() }
                }
            } header: { Text("Your phone") } footer: {
                note(s.phone ? "Your phone and this Mac talk through lordmouse.com, sealed so that only they can read it. You approve each phone on this Mac, and anything risky still asks first."
                             : "Ask LordMouse to do things on this Mac from your phone. Off unless you turn it on.")
            }
            .onReceive(NotificationCenter.default.publisher(for: .phonesChanged)) { _ in s.phones = Relay.phones }
            Section {
                Toggle("Let AI agents use LordMouse", isOn: $s.agents).onChange(of: s.agents) { m.updateBridge() }
                if s.agents {
                    ForEach(Connect.Client.allCases) { c in
                        HStack {
                            Text(c.title)
                            Spacer()
                            if s.linked.contains(c) {
                                Label("Connected", systemImage: "checkmark.circle.fill").labelStyle(.titleAndIcon).foregroundStyle(.green).font(.callout)
                                Button("Remove") { s.link(c, false) }
                            } else if Connect.installed(c) {
                                Button("Connect") { s.link(c, true) }
                            } else {
                                Text("Not on this Mac").foregroundStyle(.secondary).font(.callout)
                            }
                        }
                    }
                    if let t = s.linkNote { note(verbatim: t) }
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
                note(s.agents ? "LordMouse asks you before each new session, and before anything risky. Agents can look, do, wait for things, and stop what they started."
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
    }

    var privacy: some View {
        Form {
            Section("Updates") {
                Toggle("Check for updates automatically", isOn: Binding(get: { Update.automatic == true }, set: { Update.automatic = $0 }))
                note("Once a day LordMouse asks GitHub whether there’s a newer version, and tells you. It installs only versions signed by its developer.")
            }
            Section("Help LordMouse grow") {
                Toggle("Share anonymous usage counts", isOn: Binding(get: { m.sharing == true }, set: { m.share($0) }))
                note("Once a day: the app and macOS versions, your language, which kind of AI you use, which options are on, and how many requests worked, failed or asked first. Never what you say, type or see, which apps you use, or your AI key or model. The server works out your country from the connection and doesn’t keep the address.")
                Link("See the totals at lordmouse.com/stats", destination: URL(string: "https://lordmouse.com/stats")!).font(.callout)
                if m.sharing == true {
                    DisclosureGroup("Exactly what’s sent") {
                        Text(Usage.preview(version: Model.version)).font(.system(.caption, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }.font(.callout)
                }
            }
        }.formStyle(.grouped)
    }

    var sentNote: String {
        let p = s.provider
        var t = p.isRemote
            ? String(localized: "When a request needs it, LordMouse sends \(p.shortLabel) what you asked and the names and text in the app’s window. Never what’s in password fields. Simple commands still run on this Mac.")
            : String(localized: "Runs on this Mac through \(p.shortLabel). Nothing leaves it.")
        if p == .claude { t += " " + String(localized: "If Claude declines a request, Anthropic may answer it with another Claude model instead.") }
        return t
    }
    func note(_ t: LocalizedStringKey) -> some View { Text(t).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
    func note(verbatim t: String) -> some View { Text(verbatim: t).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}
