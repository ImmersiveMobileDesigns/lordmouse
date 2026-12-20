import AVFoundation

/// Says replies out loud with the voice chosen in System Settings > Accessibility > Spoken Content. On this Mac only.
@MainActor public final class Mouth: NSObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    private var done: CheckedContinuation<Void, Never>?
    public var speaking: Bool {
        #if DEBUG
        if let v = Self.pretendVoice { return v.isSpeaking }
        #endif
        return synth.isSpeaking
    }
    /// Told when it starts and stops talking, so listening for the wake phrase can pause.
    public var onSpeaking: (Bool) -> Void = { _ in }
    public var volume: Float = 1
    private var last = "", ended = Date.distantPast
    /// What it is saying, or said in the last 2.5 seconds, else "". The recogniser can hand over LordMouse's own words
    /// a moment after it stops, and they must not become a request.
    public var saying: String { speaking || Date().timeIntervalSince(ended) < 2.5 ? just + last : "" }
    /// What it said right before this, while its words can still come in as well.
    private var earlier = (text: "", ended: Date.distantPast)
    private var just: String { earlier.text.isEmpty || Date().timeIntervalSince(earlier.ended) >= 2.5 ? "" : earlier.text + "\n" }
    /// A phrase that begins now may be LordMouse's own voice in the microphone.
    public var overOwnVoice: Bool { speaking || Date().timeIntervalSince(ended) < 0.7 }

    /// When it came to which part of the text.
    private var read: [(at: Date, from: Int, to: Int)] = [], now: ObjectIdentifier?
    /// What it was reading from a moment on until now, with a few words around it. A long answer has a "no" in it somewhere, and that is no
    /// reason to take the person's for LordMouse's while it reads something else. All it says when the voice doesn't tell.
    public func near(since: Date) -> String {
        let all = saying
        guard !all.isEmpty, let first = read.first, let end = read.last, since >= first.at else { return all }
        // The sound comes a little after the voice has counted the word.
        // Of what it said right before, only the end can still be on its way.
        return just.split(whereSeparator: \.isWhitespace).suffix(8).joined(separator: " ") + " " + Self.piece(last, read.last { $0.at <= since.addingTimeInterval(-1.5) }?.from ?? 0, end.to)
    }
    /// From one place in a text to another, and three words more.
    nonisolated static func piece(_ text: String, _ from: Int, _ to: Int) -> String {
        let t = text as NSString, to = min(to, t.length), from = min(from, to)
        return t.substring(with: NSRange(location: from, length: to - from)) + t.substring(from: to).split(separator: " ", omittingEmptySubsequences: false).prefix(4).joined(separator: " ")
    }
    #if DEBUG
    /// For the app's own checks: nothing is heard, and what it would have said is kept.
    public static var silent = false
    /// A voice that takes as long as a real one, for the checks of what happens while it talks. Without it nothing said takes any time.
    public protocol Pretend: AnyObject {
        @MainActor var isSpeaking: Bool { get }
        /// `word`: where it is in the text. `over`: it has come to the end, and wasn't stopped.
        @MainActor func speak(_ text: String, word: @escaping @MainActor (Int, Int) -> Void, over: @escaping @MainActor () -> Void)
        @MainActor func stop()
    }
    public static var pretendVoice: (any Pretend)?
    public var told: [String] = []
    #endif

    public override init() { super.init(); synth.delegate = self }

    /// Returns when it has finished talking or was stopped.
    public func say(_ text: String) async {
        cut()
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        #if DEBUG
        if Self.silent {
            told.append(t)
            guard let v = Self.pretendVoice else { return }
            begins(t)
            await withCheckedContinuation { c in
                done = c
                v.speak(t, word: { self.read.append((Date(), $0, $1)) }, over: { self.done?.resume(); self.done = nil })
            }
            ended = Date(); onSpeaking(false)
            return
        }
        #endif
        let u = AVSpeechUtterance(string: t), chosen = AVSpeechSynthesisVoice(identifier: Preferences.voice)
        // Hindi read by an English voice is silence or noise. Without a voice for it, the words on the panel have to do.
        let codes = Self.written(t), usual = chosen ?? AVSpeechSynthesisVoice(language: nil)
        var needed: AVSpeechSynthesisVoice?
        if let codes, !codes.contains(Self.code(usual?.language ?? "en")) {
            guard let id = codes.lazy.compactMap({ Self.voices(for: $0).first?.0 }).first else { return }
            needed = AVSpeechSynthesisVoice(identifier: id)
        }
        else if let other = TwoLanguages.toRead(t, usual: Self.code(usual?.language ?? "en")), let v = Self.voices(for: other).first { needed = AVSpeechSynthesisVoice(identifier: v.0) }
        if let v = needed ?? chosen {
            u.voice = v
            u.rate = AVSpeechUtteranceMinimumSpeechRate + (AVSpeechUtteranceMaximumSpeechRate - AVSpeechUtteranceMinimumSpeechRate) * Preferences.voiceSpeed
        } else {
            u.prefersAssistiveTechnologySettings = true      // the voice and speed in System Settings
        }
        u.volume = volume
        begins(t); now = ObjectIdentifier(u)
        await withCheckedContinuation { c in done = c; synth.speak(u) }
        ended = Date()
        onSpeaking(false)
    }

    private func begins(_ t: String) {
        // One right after the other: the words of the first are still on their way.
        earlier = Date().timeIntervalSince(ended) < 2.5 ? (text: last, ended: ended) : (text: "", ended: Date.distantPast)
        last = t; read = []
        onSpeaking(true)
    }
    private static func code(_ language: String) -> String { Locale(identifier: language).language.languageCode?.identifier ?? "en" }
    /// The languages written in the letters most of a text is in. Nil for Latin letters, which any voice can read out.
    nonisolated static func written(_ text: String) -> [String]? {
        func of(_ v: UInt32) -> [String]? {
            switch v {
            case 0x900...0x97F: ["hi", "mr"]; case 0x980...0x9FF: ["bn"]; case 0xA00...0xA7F: ["pa"]; case 0xA80...0xAFF: ["gu"]; case 0xB80...0xBFF: ["ta"]
            case 0xC00...0xC7F: ["te"]; case 0xC80...0xCFF: ["kn"]; case 0xD00...0xD7F: ["ml"]; case 0x600...0x6FF: ["ar", "ur", "fa"]; case 0x590...0x5FF: ["he"]
            case 0x400...0x4FF: ["ru", "uk", "bg"]; case 0x370...0x3FF: ["el"]; case 0xE00...0xE7F: ["th"]; case 0xAC00...0xD7AF: ["ko"]
            case 0x3040...0x30FF: ["ja"]; case 0x4E00...0x9FFF: ["zh", "yue", "ja"]; default: nil
            }
        }
        let letters = text.unicodeScalars.filter { $0.properties.isAlphabetic }
        var counts: [[String]: Int] = [:]
        for l in letters { if let x = of(l.value) { counts[x, default: 0] += 1 } }
        // Japanese is written in both kinds of characters: any kana at all makes it Japanese.
        if let kana = counts[["ja"]] { counts[["ja"]] = kana + (counts.removeValue(forKey: ["zh", "yue", "ja"]) ?? 0) }
        return counts.max { $0.value < $1.value }.flatMap { $0.value * 2 > letters.count ? $0.key : nil }
    }

    /// Voices for a language, best first: premium, then enhanced, then the rest.
    public static func voices(for language: String) -> [(String, String)] {
        let code = Locale(identifier: language).language.languageCode?.identifier ?? "en"
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { Locale(identifier: $0.language).language.languageCode?.identifier == code }
            .sorted { ($0.quality.rawValue, $1.name) > ($1.quality.rawValue, $0.name) }
            .map { v in
                let q = v.quality == .premium ? " (Premium)" : v.quality == .enhanced ? " (Enhanced)" : ""
                let region = Locale.current.localizedString(forRegionCode: Locale(identifier: v.language).region?.identifier ?? "") ?? ""
                return (v.identifier, v.name + q + (region.isEmpty ? "" : " – " + region))
            }
    }

    /// How often it was told to be quiet. What waits for its turn is no longer wanted then.
    public private(set) var stops = 0
    public func stop() { stops += 1; cut() }
    /// It says this no further, since it has its answer. What waits for the end of it is said all the same.
    public func skip() { cut() }
    private func cut() {
        if speaking { ended = Date() }
        #if DEBUG
        Self.pretendVoice?.stop()
        #endif
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        done?.resume(); done = nil
    }

    nonisolated public func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u), at = Date()
        Task { @MainActor in if self.now == id { self.read.append((at, r.location, r.location + r.length)) } }
    }
    nonisolated public func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { over(u) }
    nonisolated public func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { over(u) }
    /// The end of one that was cut off can be told after the next one has begun. It isn't the end of that.
    nonisolated private func over(_ u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        Task { @MainActor in if self.now == id { self.done?.resume(); self.done = nil } }
    }
}
