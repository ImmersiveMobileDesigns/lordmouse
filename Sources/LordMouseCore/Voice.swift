import AppKit
import AVFoundation
import CoreAudio
import Speech

/// Speech to text with Apple's on-device recogniser. Audio is never saved, and never leaves the Mac unless the person chose to have what
/// they say with the shortcut held written down by a company, on their own key (`OwnKey`).
/// macOS 26 and later use SpeechAnalyzer. macOS 14 and 15 use the older recogniser, set to on-device only, and so does a newer
/// macOS on a Mac whose hardware the new one doesn't support.
public final class Voice: @unchecked Sendable {
    public enum Problem: Telling {
        case language, missing, microphone, permission, unplugged
        public var said: Said {
            switch self {
            case .language: Said("macOS can't recognise your language on this Mac yet.")
            case .missing: Said("macOS still needs to download its speech files. Open Setup to start that.")
            case .microphone: Said("No microphone was found.")
            case .unplugged: Said("The microphone was unplugged, so I stopped listening.")
            case .permission: Said("LordMouse needs your OK for speech recognition in System Settings > Privacy & Security > Speech Recognition.")
            }
        }
    }

    /// These three only with `gate`: the microphone, the conversation and whoever closes it all come to them, each from its own thread.
    private var modern: AnyObject?              // Listener26, on macOS 26 and later
    private var older: OlderListener?
    /// Listens for the second language, if the person picked one, and what each of the two makes of the phrase so far.
    private var second: AnyObject?, halves: (TwoLanguages.Heard, TwoLanguages.Heard)?
    private let both: Bool
    /// The language of the phrase that `finish` or `next` returned last, as a code like "hi", when it listened for two.
    private var language: String?
    public func heardIn() async -> String { if let language { return language }; return await Self.listeningFor() }
    private let engine = AVAudioEngine()
    private var tapped = false
    public var onText: @Sendable (String) -> Void = { _ in }
    public var onLevel: @Sendable (Float) -> Void = { _ in }
    /// The microphone went away while listening, and there is no other to go on with.
    public var onLost: @Sendable () -> Void = {}
    private var hush = Hush(), turn = 0
    private let gate = NSLock()
    private var held: Held?                     // what is heard while one phrase ends and the next begins, or before it is known that the person talks
    private var loudest: Float = 0, wasLoudest: Float = 0
    /// The sound of the phrase that is heard now, and of the one that `finish` or `next` returned last. Only when it was asked to keep it.
    private var tape: Held?, lastTape: Held?
    private var watching: NSObjectProtocol?

    /// `both`: also for the second language in Settings.
    public init(both: Bool = true) {
        self.both = both
        // A microphone plugged in, unplugged or changed stops the engine: go on with the one there is now, else say so.
        watching = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in self?.microphoneChanged() }
    }
    deinit { if let watching { NotificationCenter.default.removeObserver(watching) } }

    private func microphoneChanged() {
        guard tapped, !engine.isRunning else { return }
        engine.inputNode.removeTap(onBus: 0); tapped = false
        do { try startMicrophone() } catch { onLost() }
    }

    /// Whether the older recogniser listens. On macOS 26 and later only where macOS says this Mac can't run the new one: that one
    /// would then know no language at all, and voice would never work.
    static var older: Bool {
        #if DEBUG
        // Test builds can try the older one on any Mac.
        if ProcessInfo.processInfo.environment["LORDMOUSE_OLDSPEECH"] != nil { return true }
        if let supported { return !supported }
        #endif
        if #available(macOS 26, *) { return !SpeechTranscriber.isAvailable }
        return true
    }
    #if DEBUG
    /// What a test makes of `SpeechTranscriber.isAvailable`.
    @TaskLocal static var supported: Bool?
    #endif

    /// The language it listens for, as a code like "hi".
    public static func listeningFor() async -> String { await locale()?.language.languageCode?.identifier ?? "en" }
    /// The language picked in Settings, else the Mac's own, else US English.
    static func locale(_ chosen: String = Preferences.listenLanguage) async -> Locale? {
        if #available(macOS 26, *), !Self.older {
            for l in (chosen.isEmpty ? [] : [Locale(identifier: chosen)]) + [Locale.current, Locale(identifier: "en-US")] {
                if let found = await Listener26.supported(l) { return found }
            }
            return nil
        }
        let known = SFSpeechRecognizer.supportedLocales()
        for id in [chosen, Locale.current.identifier, "en-US"] where !id.isEmpty {
            let l = Locale(identifier: id)
            if known.contains(where: { $0.identifier(.bcp47) == l.identifier(.bcp47) }) { return l }
            if let same = known.first(where: { $0.language.languageCode == l.language.languageCode && $0.region == l.region }) { return same }
        }
        return nil
    }
    /// The one of these that comes nearest to `l`, always in the same language, or Hindi could become English. For a region macOS has no speech for,
    /// like German in India, its own `supportedLocale(equivalentTo:)` says Austria now and Switzerland a moment later, and each has files of its own.
    static func nearest(to l: Locale, in all: [Locale]) -> Locale? {
        let same = all.filter { $0.language.languageCode == l.language.languageCode }.map { $0.identifier(.bcp47) }.sorted()
        guard let first = same.first else { return nil }
        return Locale(identifier: Bundle.preferredLocalizations(from: same, forPreferences: [l.identifier(.bcp47)]).first ?? first)
    }
    /// What it listens in while no language is picked, by name. It isn't always the Mac's own: macOS may not know that one.
    public static func usualLanguage() async -> String? {
        guard let id = await locale("")?.identifier(.bcp47) else { return nil }
        return Locale.current.localizedString(forIdentifier: id) ?? id
    }
    /// Languages this Mac can listen in, for the picker: identifier and name in the person's own language.
    public static func languages() async -> [(String, String)] {
        let all: [Locale]
        if #available(macOS 26, *), !Self.older { all = await Listener26.locales() } else { all = Array(SFSpeechRecognizer.supportedLocales()) }
        return all.map { l in
            let id = l.identifier(.bcp47)
            return (id, Locale.current.localizedString(forIdentifier: id) ?? id)
        }.sorted { $0.1 < $1.1 }
    }

    /// What macOS says about something LordMouse needs its OK for.
    public enum Access: Sendable { case allowed, notAsked, refused }
    /// Apple's speech files for the person's language.
    public enum Files: Sendable { case here, canGet, withDictation, noLanguage }

    #if DEBUG
    /// What a test makes of the microphone, so it never listens to anybody.
    nonisolated(unsafe) public static var pretend: Access?
    nonisolated(unsafe) public static var pretendFiles: Files?
    #endif
    /// The microphone. Looking never asks.
    public static var hearing: Access {
        #if DEBUG
        if let pretend { return pretend }
        #endif
        return switch AVCaptureDevice.authorizationStatus(for: .audio) { case .authorized: .allowed; case .notDetermined: .notAsked; default: .refused }
    }
    /// Speech recognition, which macOS asks about separately for the older recogniser. For the new one it doesn't.
    public static var speech: Access {
        if #available(macOS 26, *), !Self.older { return .allowed }
        return switch SFSpeechRecognizer.authorizationStatus() { case .authorized: .allowed; case .notDetermined: .notAsked; default: .refused }
    }
    /// macOS asks the person, once. Only called from the Setup button.
    public static func askMicrophone() async {
        #if DEBUG
        if Pretended.instead("the microphone") { return }
        #endif
        _ = await AVCaptureDevice.requestAccess(for: .audio)
    }
    public static func askSpeech() async {
        guard speech == .notAsked else { return }
        #if DEBUG
        if Pretended.instead("speech recognition") { return }
        #endif
        _ = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
    }

    public static func files() async -> Files {
        #if DEBUG
        if let pretendFiles { return pretendFiles }
        #endif
        guard let l = await locale() else { return .noLanguage }
        if #available(macOS 26, *), !Self.older { return await Listener26.onThisMac(l) ? .here : .canGet }
        guard let r = SFSpeechRecognizer(locale: l) else { return .noLanguage }
        return r.supportsOnDeviceRecognition ? .here : .withDictation
    }
    /// Asks macOS to fetch Apple's speech files for this language, and says how far it is, 0 to 1. Only called from the Setup button.
    /// For the older recogniser they come with Dictation, which only the person can turn on.
    public static func install(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        guard let l = await locale() else { throw Problem.language }
        guard #available(macOS 26, *), !Self.older else { throw Problem.missing }
        try await Listener26.install(l, progress: progress)
    }

    /// The shortcut went down: it listens from that moment, before the recogniser is ready and before it is known whether the person talks
    /// or only taps the keys. So their first word isn't lost. `begin` hands on what was heard by then, and `cancel` drops it.
    public func warm() throws {
        if tapped { return }
        hold(true)
        do { try startMicrophone() } catch { drop(); throw error }
    }
    /// In a conversation: from here on what is heard belongs to the next phrase. `next` ends the one so far.
    public func split() { hold(true) }
    /// It was one phrase after all, so what was heard since `split` belongs to it.
    public func join() { hold(false, new: false) }
    /// The loudest it got since this phrase began, 0 to 1: a dead microphone gives almost nothing.
    public var peak: Float { gate.lock(); defer { gate.unlock() }; return loudest }
    /// The same for the phrase that `finish` or `next` returned last.
    public var lastPeak: Float { gate.lock(); defer { gate.unlock() }; return wasLoudest }

    /// `hints` are names on screen, so "Wi-Fi" is heard as "Wi-Fi".
    /// `keeps`: keep the sound of the phrase in memory, for `sound`.
    public func begin(hints: [String] = [], keeps: Bool = false) async throws {
        fresh()
        gate.withLock { tape = keeps ? Held(most: OwnKey.longest + 1) : nil }
        let mine = newTurn()
        // Not when it was cancelled meanwhile: what waits then belongs to whoever pressed the keys again.
        defer { if isTurn(mine) { hold(false) } }
        let hints = Preferences.expectedNames + hints      // the person's own list comes first: only a hundred are taken
        guard let l = await Self.locale() else { throw Problem.language }
        // Words that arrive late, from a phrase already ended, don't count toward the next one.
        let say: @Sendable (String) -> Void = { [weak self] t in if let self, self.isTurn(mine) { self.onText(t) } }
        // Those that come while the phrase is being ended still belong to it.
        let way = OnTheWay()
        gate.withLock { onTheWay = way }
        if #available(macOS 26, *), !Self.older {
            let m = Listener26()
            var also: Listener26?
            // Without its files it goes on with the first alone.
            if both, let l2 = await Self.otherLocale(than: l), await Listener26.onThisMac(l2) {
                func empty(_ l: Locale) -> TwoLanguages.Heard { .init(text: "", sure: 0, least: 0, language: l.language.languageCode?.identifier ?? "en") }
                gate.withLock { halves = (empty(l), empty(l2)) }
                let o = Listener26(), better: @Sendable (Bool, String, Float) -> Void = { [weak self] first, t, sure in self?.heardHalf(first, t, sure, say) }
                try await m.begin(l, hints: hints, say: { [weak m] in way.add($0, first: true); better(true, $0, m?.average ?? 0) })
                do { try await o.begin(l2, hints: hints, say: { [weak o] in way.add($0, first: false); better(false, $0, o?.average ?? 0) }); also = o } catch { await o.cancel() }
            } else { gate.withLock { halves = nil }; try await m.begin(l, hints: hints, say: { way.add($0, first: true); say($0) }) }
            if !gate.withLock({ if turn == mine { modern = m; second = also }; return turn == mine }) { await m.cancel(); await also?.cancel() }
        } else {
            let o = OlderListener()
            try await o.begin(l, hints: hints, say: { way.add($0, first: true); say($0) })
            if !gate.withLock({ if turn == mine { older = o }; return turn == mine }) { o.cancel() }
        }
    }

    /// Whether a phrase is over: the person has been quiet for `pause`. The recogniser's words come up to two seconds
    /// after the sound, so the sound is what counts, or two phrases run together. In a room that is never quiet, no new
    /// words for a while ends it too.
    public func phraseOver(pause: TimeInterval, sinceWords: TimeInterval) -> Bool {
        gate.lock(); defer { gate.unlock() }
        return hush.quiet > pause || sinceWords > max(2, pause * 2)
    }

    /// When the person began to say what is showing just now for the first time. The words come up to two seconds after the sound, and at the
    /// least half a second. In a room that is never quiet the sound tells nothing, so it goes back no more than three.
    public func began(_ now: Date = Date()) -> Date {
        gate.lock(); defer { gate.unlock() }
        return now.addingTimeInterval(-min(3, max(0.5, hush.since)))
    }

    public func feed(_ b: AVAudioPCMBuffer) {
        gate.lock(); defer { gate.unlock() }
        if let r = Self.loudness(b) { hush.hear(r, for: Double(b.frameLength) / b.format.sampleRate); if held == nil { loudest = max(loudest, r) } }
        if held != nil { held!.add(b); return }
        pass(b)
    }
    private func pass(_ b: AVAudioPCMBuffer) {
        tape?.add(b)
        if #available(macOS 26, *), let m = modern as? Listener26 { m.feed(b); (second as? Listener26)?.feed(b) } else { older?.feed(b) }
    }
    private func heardHalf(_ first: Bool, _ t: String, _ sure: Float, _ say: (String) -> Void) {
        gate.lock()
        guard var h = halves else { gate.unlock(); return }
        if first { h.0.text = t; h.0.sure = sure } else { h.1.text = t; h.1.sure = sure }
        halves = h
        gate.unlock()
        say(TwoLanguages.better(h.0, h.1).text)
    }

    /// In a conversation: ends the phrase so far and listens on for the next. The microphone stays on, and what it hears
    /// in between goes to the next phrase, so nothing said is lost. Returns the words, and how sure the recogniser was, 0 to 1.
    public func next(hints: [String] = [], keeps: Bool = false) async throws -> (String, Float) {
        hold(true)
        defer { hold(false) }
        let said = try await conclude()
        try await begin(hints: hints, keeps: keeps)
        return said
    }
    /// The sound of the phrase that `finish` or `next` returned last, handed over once. Nil when it wasn't kept, or got too long.
    public func sound() -> Sound? {
        let t = gate.withLock { let t = lastTape; lastTape = nil; return t }
        return t.flatMap { $0.lost ? nil : Sound($0.sound) }
    }
    @discardableResult private func newTurn() -> Int { gate.lock(); defer { gate.unlock() }; turn += 1; return turn }
    private func isTurn(_ n: Int) -> Bool { gate.lock(); defer { gate.unlock() }; return turn == n }
    private func hold(_ on: Bool, new: Bool = true) {
        gate.lock(); defer { gate.unlock() }
        if on { held = held ?? Held(); return }
        guard let h = held else { return }
        held = nil; loudest = max(new ? 0 : loudest, h.sound.compactMap(Self.loudness).max() ?? 0)
        h.sound.forEach(pass)
    }
    private func fresh() { gate.lock(); if held == nil { loudest = 0 }; gate.unlock() }
    private func drop() { gate.lock(); held = nil; loudest = 0; tape = nil; lastTape = nil; gate.unlock() }
    private func conclude() async throws -> (String, Float) {
        let (modern, second, older) = gate.withLock { (self.modern, self.second, self.older) }
        // Only these: when it was cancelled meanwhile, the next ones may be here already.
        defer { gate.withLock { if self.modern === modern { self.modern = nil }; if self.second === second { self.second = nil }; if self.older === older { self.older = nil } } }
        newTurn(); language = nil; wasOnTheWay = []
        let way = gate.withLock { onTheWay }
        gate.withLock { wasLoudest = loudest; lastTape = tape; tape = nil }
        if #available(macOS 26, *), let m = modern as? Listener26 {
            guard let o = second as? Listener26, let h = gate.withLock({ halves }) else { let t = try await m.finish(); wasOnTheWay = way?.words(first: true) ?? []; return (t, m.sure) }
            async let other = try? o.finish()
            let mine = try await m.finish(), theirs = await other ?? ""
            let won = TwoLanguages.better(.init(text: mine, sure: m.average, least: m.sure, language: h.0.language), .init(text: theirs, sure: o.average, least: o.sure, language: h.1.language))
            language = won.language; wasOnTheWay = way?.words(first: won.language == h.0.language) ?? []
            return (won.text, won.least)
        }
        let t = await older?.finish() ?? ""
        wasOnTheWay = way?.words(first: true) ?? []
        return (t, older?.sure ?? 0)
    }

    /// Whether a microphone is connected and picked as the Mac's sound input. Many desktop Macs have none.
    public static var hasMicrophone: Bool {
        var id = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var what = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &what, 0, nil, &size, &id) == noErr && id != kAudioObjectUnknown
    }

    /// The format to listen to the microphone in. Always ask here before installing a tap: with no microphone, or one that just
    /// changed, installTap raises an Objective-C exception. Swift can't catch it, and the app crashes at the next click.
    static func microphoneFormat(_ node: AVAudioInputNode) throws -> AVAudioFormat {
        let f = node.outputFormat(forBus: 0), hardware = node.inputFormat(forBus: 0)
        guard hasMicrophone, canListen(f, hardware: (hardware.sampleRate, hardware.channelCount)) else { throw Problem.microphone }
        return f
    }
    /// With no microphone the engine still offers 44,100 Hz stereo. Only the hardware's own format tells the truth: 0 Hz, no channels.
    static func canListen(_ f: AVAudioFormat, hardware: (rate: Double, channels: AVAudioChannelCount)) -> Bool {
        hardware.rate > 0 && hardware.channels > 0 && f.channelCount > 0 && f.sampleRate == hardware.rate
    }

    /// Taps a node and starts its engine. If the engine can't start, as with a microphone another app has to itself, the tap goes
    /// again: macOS ends the whole app when a second one is put on the same node.
    static func tap(_ node: AVAudioNode, buffer: AVAudioFrameCount, format: AVAudioFormat, start: () throws -> Void, heard: @escaping AVAudioNodeTapBlock) throws {
        node.installTap(onBus: 0, bufferSize: buffer, format: format, block: heard)
        do { try start() } catch { node.removeTap(onBus: 0); throw error }
    }

    public func startMicrophone() throws {
        if tapped { return }
        #if DEBUG
        if let pretendMicrophone { try pretendMicrophone(); tapped = true; return }
        #endif
        let node = engine.inputNode, f = try Self.microphoneFormat(node)
        try Self.tap(node, buffer: 1024, format: f, start: { engine.prepare(); try engine.start() }) { [weak self] heard, _ in
            // Its own copy: the engine may use the buffer again, and this one can wait for the next phrase.
            guard let self, let b = heard.copy() as? AVAudioPCMBuffer else { return }
            if let d = b.floatChannelData?[0] {
                var sum: Float = 0
                for i in 0..<Int(b.frameLength) { sum += d[i] * d[i] }
                self.onLevel(min(1, (sum / Float(max(1, b.frameLength))).squareRoot() * 12))
            }
            self.feed(b)
        }
        tapped = true
    }

    private func closeMicrophone() {
        guard gate.withLock({ let was = tapped; tapped = false; return was }) else { return }
        #if DEBUG
        if pretendMicrophone != nil { return }
        #endif
        engine.inputNode.removeTap(onBus: 0); engine.stop()
    }
    #if DEBUG
    /// What a test opens in place of the microphone, so it never listens to anybody.
    public var pretendMicrophone: (() throws -> Void)?
    #endif
    /// The microphone is on.
    public var isOpen: Bool { tapped }
    /// A recogniser stands ready or listens.
    var isReady: Bool { gate.withLock { modern != nil || older != nil } }

    /// How sure the recogniser was of what `finish` returned last, 0 to 1. 0: it doesn't tell.
    public private(set) var sure: Float = 0
    /// What the recogniser made of the phrase that `finish` or `next` returned last while it was still being heard, one after the other.
    /// With two languages only what the one said whose words count.
    public private(set) var wasOnTheWay: [String] = []
    private var onTheWay: OnTheWay?
    private final class OnTheWay: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [(first: Bool, words: String)] = []
        func add(_ t: String, first: Bool) { lock.withLock { all.append((first, t)) } }
        func words(first: Bool) -> [String] { lock.withLock { all.filter { $0.first == first }.map(\.words) } }
    }
    /// Returns what was said.
    public func finish() async throws -> String {
        closeMicrophone()
        let (said, sure) = try await conclude()
        self.sure = sure
        return said
    }

    public func cancel() async {
        // One that is still being made ready ends itself, once it sees that its turn is over.
        newTurn(); closeMicrophone(); drop()
        let (modern, second, older) = gate.withLock { let all = (self.modern, self.second, self.older); self.modern = nil; self.second = nil; self.older = nil; return all }
        if #available(macOS 26, *) { await (modern as? Listener26)?.cancel(); await (second as? Listener26)?.cancel() }
        older?.cancel()
    }
}

/// SpeechAnalyzer, macOS 26 and later.
extension Voice {
    static func loudness(_ b: AVAudioPCMBuffer) -> Float? {
        let n = Int(b.frameLength)
        guard n > 0 else { return nil }
        var sum: Float = 0
        if let d = b.floatChannelData?[0] { for i in 0..<n { sum += d[i] * d[i] } }
        else if let d = b.int16ChannelData?[0] { for i in 0..<n { let x = Float(d[i]) / 32768; sum += x * x } }
        else { return nil }
        return (sum / Float(n)).squareRoot()
    }
}

/// Sound that waits for the recogniser. If that never comes, only the newest few seconds are kept.
struct Held {
    static let most: TimeInterval = 8
    private let limit: TimeInterval
    private(set) var sound: [AVAudioPCMBuffer] = [], seconds: TimeInterval = 0
    /// Whether some of it had to go.
    private(set) var lost = false
    init(most: TimeInterval = Held.most) { limit = most }
    mutating func add(_ b: AVAudioPCMBuffer) {
        func long(_ b: AVAudioPCMBuffer) -> TimeInterval { Double(b.frameLength) / b.format.sampleRate }
        sound.append(b); seconds += long(b)
        while seconds > limit, sound.count > 1 { seconds -= long(sound.removeFirst()); lost = true }
    }
}

/// How long the person has been quiet: sound counts as talking when it stands out from the room's own noise.
struct Hush {
    private(set) var quiet: TimeInterval = 0
    /// How long ago the last stretch of talking began. A gap this short is still the same breath: "stop, stop, stop".
    private(set) var since: TimeInterval = 0
    private static let gap: TimeInterval = 0.5
    private var room: Float = 0.005

    mutating func hear(_ loudness: Float, for seconds: TimeInterval) {
        // The room is the quietest it has been lately: down at once, up slowly.
        room = min(max(loudness, 0.0005), room * Float(pow(1.3, seconds)))
        let loud = loudness > max(0.003, room * 3.5)
        since = loud && (since == 0 || quiet > Self.gap) ? seconds : since == 0 ? 0 : since + seconds
        quiet = loud ? 0 : quiet + seconds
    }
}

@available(macOS 26, *)
final class Listener26: @unchecked Sendable {
    /// These, the format and the task only with `lock`: it can be ended from two places at once.
    private var analyzer: SpeechAnalyzer?
    var input: AsyncStream<AnalyzerInput>.Continuation?
    private var reader: Task<(String, Float), Error>?
    /// Words as they are heard, from either of Apple's two recognisers.
    private struct Heard: Sendable { let text: AttributedString, final: Bool }
    private var converter: AVAudioConverter?
    private var format: AVAudioFormat?
    /// How sure it was of the finished words, 0 to 1: the least sure of them.
    private(set) var sure: Float = 0
    /// The same on average, also of the words so far. 0: it doesn't tell.
    var average: Float { lock.withLock { mean } }
    private var mean: Float = 0
    private let lock = NSLock()

    static func module(_ l: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [.transcriptionConfidence])
    }
    /// The recogniser behind Dictation. It hears Hindi, Dutch, Russian, Arabic and many more that the other one doesn't know, on this Mac too.
    static func dictation(_ l: Locale) -> DictationTranscriber {
        DictationTranscriber(locale: l, contentHints: [.shortForm], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [.transcriptionConfidence])
    }
    private static func same(_ a: Locale, _ b: Locale) -> Bool { a.identifier(.bcp47) == b.identifier(.bcp47) }
    /// The newer one is better, so it is used for every language it knows.
    static func dictates(_ l: Locale) async -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["LORDMOUSE_DICTATION"] != nil { return true }      // to try it with a language that is on this Mac
        #endif
        return !(await SpeechTranscriber.supportedLocales.contains { same($0, l) })
    }
    static func supported(_ l: Locale) async -> Locale? {
        if let x = Voice.nearest(to: l, in: await SpeechTranscriber.supportedLocales) { return x }
        return Voice.nearest(to: l, in: await DictationTranscriber.supportedLocales)
    }
    static func locales() async -> [Locale] {
        let new = await SpeechTranscriber.supportedLocales
        return new + (await DictationTranscriber.supportedLocales).filter { d in !new.contains { same($0, d) } }
    }
    /// AssetInventory says "supported" until an app reserves a language, even when the files are already here.
    static func onThisMac(_ l: Locale) async -> Bool {
        let here = await dictates(l) ? await DictationTranscriber.installedLocales : await SpeechTranscriber.installedLocales
        return here.contains { same($0, l) }
    }
    static func install(_ l: Locale, progress: @escaping @Sendable (Double) -> Void) async throws {
        let needed: [any SpeechModule] = await dictates(l) ? [dictation(l)] : [module(l)]
        if let r = try await AssetInventory.assetInstallationRequest(supporting: needed) {
            let watching = r.progress.observe(\.fractionCompleted, options: .initial) { p, _ in progress(p.fractionCompleted) }
            defer { watching.invalidate() }
            try await r.downloadAndInstall()
        }
        // No error isn't proof: say it worked only once the files are here.
        for _ in 0..<10 { if await onThisMac(l) { return }; try await Task.sleep(for: .milliseconds(300)) }
        throw Voice.Problem.missing
    }

    func begin(_ l: Locale, hints: [String], say: @escaping @Sendable (String) -> Void) async throws {
        guard await Self.onThisMac(l) else { throw Voice.Problem.missing }
        let t: any SpeechModule, results: AsyncThrowingStream<Heard, Error>
        if await Self.dictates(l) { let d = Self.dictation(l); t = d; results = Self.stream { put in for try await r in d.results { put(Heard(text: r.text, final: r.isFinal)) } } }
        else { let m = Self.module(l); t = m; results = Self.stream { put in for try await r in m.results { put(Heard(text: r.text, final: r.isFinal)) } } }
        _ = try? await AssetInventory.reserve(locale: l)
        let a = SpeechAnalyzer(modules: [t], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t])
        if !hints.isEmpty { let c = AnalysisContext(); c.contextualStrings[.general] = Array(hints.prefix(100)); try? await a.setContext(c) }
        try await a.prepareToAnalyze(in: f)
        let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream()
        let words = Task {
            var final = "", live = "", least: Double?, all = 0.0, n = 0.0
            for try await r in results {
                let s = String(r.text.characters), told = r.text.runs.compactMap(\.transcriptionConfidence)
                let a = all + told.reduce(0, +), k = n + Double(told.count)
                if r.final { (all, n) = (a, k) }
                if k > 0 { lock.withLock { mean = Float(a / k) } }
                if r.final {
                    final += s; live = ""
                    for run in r.text.runs { if let c = run.transcriptionConfidence { least = min(least ?? 1, c) } }
                } else { live = s }
                say((final + live).trimmingCharacters(in: .whitespaces))
            }
            return ((final + live).trimmingCharacters(in: .whitespaces), Float(least ?? 0))
        }
        lock.withLock { reader = words }
        try await a.start(inputSequence: stream)
        lock.withLock { analyzer = a; input = cont; format = f; converter = nil }
    }

    private static func stream(_ read: @escaping @Sendable (_ put: (Heard) -> Void) async throws -> Void) -> AsyncThrowingStream<Heard, Error> {
        AsyncThrowingStream { c in
            let t = Task { do { try await read { c.yield($0) }; c.finish() } catch { c.finish(throwing: error) } }
            c.onTermination = { _ in t.cancel() }
        }
    }

    func feed(_ b: AVAudioPCMBuffer) {
        guard case let (format?, input?) = lock.withLock({ (format, input) }) else { return }
        if converter == nil || converter!.inputFormat != b.format { converter = AVAudioConverter(from: b.format, to: format); converter?.primeMethod = .none }
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * format.sampleRate / b.format.sampleRate) + 64) else { return }
        var given = false
        converter.convert(to: out, error: nil) { _, s in
            if given { s.pointee = .noDataNow; return nil }
            given = true; s.pointee = .haveData; return b
        }
        if out.frameLength > 0 { input.yield(AnalyzerInput(buffer: out)) }
    }

    func finish() async throws -> String {
        endInput()
        let (analyzer, reader) = lock.withLock { (self.analyzer, self.reader) }
        try await analyzer?.finalizeAndFinishThroughEndOfInput()
        defer { lock.withLock { self.analyzer = nil; self.reader = nil } }
        let (t, c) = try await reader?.value ?? ("", 0)
        sure = c
        return t
    }

    func cancel() async {
        endInput()
        let (analyzer, reader) = lock.withLock { let both = (self.analyzer, self.reader); self.analyzer = nil; self.reader = nil; return both }
        await analyzer?.cancelAndFinishNow()
        reader?.cancel()
    }
    private func endInput() { lock.withLock { let i = input; input = nil; return i }?.finish() }
}

/// The older recogniser, for macOS 14 and 15 and for Macs the new one doesn't support. Only ever on-device: it refuses to start rather than send audio to Apple.
final class OlderListener: @unchecked Sendable {
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let lock = NSLock()
    private var text = ""
    private var done: CheckedContinuation<String, Never>?
    private var ended = false
    /// How sure it was of the finished words, 0 to 1. Zero until the last words are in.
    private(set) var sure: Float = 0

    func begin(_ l: Locale, hints: [String], say: @escaping @Sendable (String) -> Void) async throws {
        await Voice.askSpeech()      // Setup has asked already
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { throw Voice.Problem.permission }
        guard let r = SFSpeechRecognizer(locale: l) else { throw Voice.Problem.language }
        guard r.supportsOnDeviceRecognition else { throw Voice.Problem.missing }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        req.taskHint = .dictation
        req.contextualStrings = Array(hints.prefix(100))
        lock.withLock { request = req }
        let hearing = r.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            self.lock.lock()
            if let result {
                self.text = result.bestTranscription.formattedString
                if result.isFinal { self.sure = result.bestTranscription.segments.map(\.confidence).min() ?? 0 }
            }
            let t = self.text, final = result?.isFinal == true || error != nil
            let c = final ? self.done : nil
            if final { self.done = nil; self.ended = true }
            self.lock.unlock()
            if result != nil { say(t) }
            c?.resume(returning: t)
        }
        lock.withLock { task = hearing }
    }

    func feed(_ b: AVAudioPCMBuffer) { lock.withLock { request }?.append(b) }

    func finish() async -> String {
        lock.withLock { request }?.endAudio()
        let t: String = await withCheckedContinuation { c in
            lock.lock()
            if ended { let t = text; lock.unlock(); c.resume(returning: t); return }
            done = c
            lock.unlock()
            // Never wait more than two seconds for the last words.
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self else { return }
                self.lock.lock(); let c = self.done; self.done = nil; let t = self.text; self.lock.unlock()
                c?.resume(returning: t)
            }
        }
        lock.withLock { task = nil; request = nil }
        return t.trimmingCharacters(in: .whitespaces)
    }

    func cancel() {
        let (task, request) = lock.withLock { let both = (self.task, self.request); self.task = nil; self.request = nil; return both }
        task?.cancel(); request?.endAudio()
        lock.lock(); let c = done; done = nil; let t = text; lock.unlock()
        c?.resume(returning: t)
    }
}
