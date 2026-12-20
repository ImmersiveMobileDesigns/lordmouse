import AppKit
import AVFoundation
import Speech

/// Speech to text with Apple's on-device recogniser. Audio is never saved and never leaves the Mac.
/// macOS 26 and later use SpeechAnalyzer. macOS 14 and 15 use the older recogniser, set to on-device only.
public final class Voice: @unchecked Sendable {
    public enum Problem: LocalizedError {
        case language, missing, microphone, permission
        public var errorDescription: String? {
            switch self {
            case .language: "macOS can't recognise your language on this Mac yet."
            case .missing: "macOS still needs to download its speech files. Open Setup to start that."
            case .microphone: "No microphone was found."
            case .permission: "LordMouse needs your OK for speech recognition in System Settings > Privacy & Security > Speech Recognition."
            }
        }
    }

    private var modern: AnyObject?              // Listener26, on macOS 26 and later
    private var older: OlderListener?
    private let engine = AVAudioEngine()
    private var tapped = false
    public var onText: @Sendable (String) -> Void = { _ in }
    public var onLevel: @Sendable (Float) -> Void = { _ in }

    public init() {}

    /// Test builds can try the macOS 14–15 recogniser on a newer Mac.
    static var older: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["LORDMOUSE_OLDSPEECH"] != nil { return true }
        #endif
        return false
    }

    /// The language picked in Settings, else the Mac's own, else US English.
    static func locale() async -> Locale? {
        let chosen = Preferences.listenLanguage
        if #available(macOS 26, *), !Self.older {
            if !chosen.isEmpty, let l = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: chosen)) { return l }
            if let l = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current) { return l }
            return await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US"))
        }
        let known = SFSpeechRecognizer.supportedLocales()
        for id in [chosen, Locale.current.identifier, "en-US"] where !id.isEmpty {
            let l = Locale(identifier: id)
            if known.contains(where: { $0.identifier(.bcp47) == l.identifier(.bcp47) }) { return l }
            if let same = known.first(where: { $0.language.languageCode == l.language.languageCode && $0.region == l.region }) { return same }
        }
        return nil
    }
    /// Languages this Mac can listen in, for the picker: identifier and name in the person's own language.
    public static func languages() async -> [(String, String)] {
        let all: [Locale]
        if #available(macOS 26, *), !Self.older { all = await SpeechTranscriber.supportedLocales } else { all = Array(SFSpeechRecognizer.supportedLocales()) }
        return all.map { l in
            let id = l.identifier(.bcp47)
            return (id, Locale.current.localizedString(forIdentifier: id) ?? id)
        }.sorted { $0.1 < $1.1 }
    }

    public static func ready() async -> Bool {
        guard let l = await locale() else { return false }
        if #available(macOS 26, *), !Self.older { return await Listener26.onThisMac(l) }
        guard let r = SFSpeechRecognizer(locale: l) else { return false }
        return r.supportsOnDeviceRecognition
    }
    /// Asks macOS to fetch Apple's speech files for this language. Only called from the Setup button.
    /// Before macOS 26 they come with Dictation, so this opens its settings.
    public static func install() async throws {
        guard let l = await locale() else { throw Problem.language }
        if #available(macOS 26, *), !Self.older { try await Listener26.install(l); return }
        await MainActor.run { _ = NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!) }
    }

    /// `hints` are names on screen, so "Wi-Fi" is heard as "Wi-Fi".
    public func begin(hints: [String] = []) async throws {
        guard let l = await Self.locale() else { throw Problem.language }
        if #available(macOS 26, *), !Self.older {
            let m = Listener26()
            try await m.begin(l, hints: hints, say: onText)
            modern = m
        } else {
            let o = OlderListener()
            try await o.begin(l, hints: hints, say: onText)
            older = o
        }
    }

    public func feed(_ b: AVAudioPCMBuffer) {
        if #available(macOS 26, *), let m = modern as? Listener26 { m.feed(b) } else { older?.feed(b) }
    }

    public func startMicrophone() throws {
        let node = engine.inputNode, f = node.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0 else { throw Problem.microphone }
        node.installTap(onBus: 0, bufferSize: 1024, format: f) { [weak self] b, _ in
            guard let self else { return }
            if let d = b.floatChannelData?[0] {
                var sum: Float = 0
                for i in 0..<Int(b.frameLength) { sum += d[i] * d[i] }
                self.onLevel(min(1, (sum / Float(max(1, b.frameLength))).squareRoot() * 12))
            }
            self.feed(b)
        }
        tapped = true
        engine.prepare()
        try engine.start()
    }

    /// Returns what was said.
    public func finish() async throws -> String {
        if tapped { engine.inputNode.removeTap(onBus: 0); engine.stop(); tapped = false }
        defer { modern = nil; older = nil }
        if #available(macOS 26, *), let m = modern as? Listener26 { return try await m.finish() }
        return await older?.finish() ?? ""
    }

    public func cancel() async {
        if tapped { engine.inputNode.removeTap(onBus: 0); engine.stop(); tapped = false }
        if #available(macOS 26, *), let m = modern as? Listener26 { await m.cancel() }
        older?.cancel()
        modern = nil; older = nil
    }
}

/// SpeechAnalyzer, macOS 26 and later.
@available(macOS 26, *)
final class Listener26: @unchecked Sendable {
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var reader: Task<String, Error>?
    private var converter: AVAudioConverter?
    private var format: AVAudioFormat?

    static func module(_ l: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
    }
    /// AssetInventory says "supported" until an app reserves a language, even when the files are already here.
    static func onThisMac(_ l: Locale) async -> Bool {
        await SpeechTranscriber.installedLocales.contains { $0.identifier(.bcp47) == l.identifier(.bcp47) }
    }
    static func install(_ l: Locale) async throws {
        try await AssetInventory.assetInstallationRequest(supporting: [module(l)])?.downloadAndInstall()
    }

    func begin(_ l: Locale, hints: [String], say: @escaping @Sendable (String) -> Void) async throws {
        let t = Self.module(l)
        guard await Self.onThisMac(l) else { throw Voice.Problem.missing }
        _ = try? await AssetInventory.reserve(locale: l)
        let a = SpeechAnalyzer(modules: [t], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t])
        if !hints.isEmpty { let c = AnalysisContext(); c.contextualStrings[.general] = Array(hints.prefix(100)); try? await a.setContext(c) }
        try await a.prepareToAnalyze(in: f)
        let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream()
        reader = Task {
            var final = "", live = ""
            for try await r in t.results {
                let s = String(r.text.characters)
                if r.isFinal { final += s; live = "" } else { live = s }
                say((final + live).trimmingCharacters(in: .whitespaces))
            }
            return (final + live).trimmingCharacters(in: .whitespaces)
        }
        try await a.start(inputSequence: stream)
        analyzer = a; input = cont; format = f; converter = nil
    }

    func feed(_ b: AVAudioPCMBuffer) {
        guard let format, let input else { return }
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
        input?.finish(); input = nil
        try await analyzer?.finalizeAndFinishThroughEndOfInput()
        defer { analyzer = nil; reader = nil }
        return try await reader?.value ?? ""
    }

    func cancel() async {
        input?.finish(); input = nil
        await analyzer?.cancelAndFinishNow()
        reader?.cancel(); analyzer = nil; reader = nil
    }
}

/// The older recogniser, for macOS 14 and 15. Only ever on-device: it refuses to start rather than send audio to Apple.
final class OlderListener: @unchecked Sendable {
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let lock = NSLock()
    private var text = ""
    private var done: CheckedContinuation<String, Never>?
    private var ended = false

    func begin(_ l: Locale, hints: [String], say: @escaping @Sendable (String) -> Void) async throws {
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            _ = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { throw Voice.Problem.permission }
        guard let r = SFSpeechRecognizer(locale: l) else { throw Voice.Problem.language }
        guard r.supportsOnDeviceRecognition else { throw Voice.Problem.missing }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        req.taskHint = .dictation
        req.contextualStrings = Array(hints.prefix(100))
        request = req
        task = r.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            self.lock.lock()
            if let result { self.text = result.bestTranscription.formattedString }
            let t = self.text, final = result?.isFinal == true || error != nil
            let c = final ? self.done : nil
            if final { self.done = nil; self.ended = true }
            self.lock.unlock()
            if result != nil { say(t) }
            c?.resume(returning: t)
        }
    }

    func feed(_ b: AVAudioPCMBuffer) { request?.append(b) }

    func finish() async -> String {
        request?.endAudio()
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
        task = nil; request = nil
        return t.trimmingCharacters(in: .whitespaces)
    }

    func cancel() {
        task?.cancel(); request?.endAudio()
        lock.lock(); let c = done; done = nil; let t = text; lock.unlock()
        c?.resume(returning: t)
        task = nil; request = nil
    }
}
