import AVFoundation

/// Hearing with the person's own key: what was said with the shortcut held is written down by OpenAI or Groq. Off until they
/// choose it in Settings. When that doesn't work, what this Mac heard counts, as before: it always listens as well.
///
/// Nothing else is sent: not the wake phrase, not what is said without the shortcut, not the names it expects, nothing while a
/// task runs, so that a "stop" never waits for anybody's server, and nothing while LordMouse waits for a yes. What comes back
/// and could be a yes doesn't count: only what this Mac heard does.
public enum OwnKey {
    public struct Service: Sendable, Equatable {
        /// The same as in Settings > AI, so one key serves both.
        public let provider: Cloud.Provider
        let model: String
        /// Dollars an hour of sound, and the fewest seconds one request is charged for. As the companies said on 25 December 2026.
        let anHour: Double, atLeast: Double
        public static func == (a: Service, b: Service) -> Bool { a.provider == b.provider }
        var url: String { provider.defaultURL + "/audio/transcriptions" }
    }
    public static let services = [Service(provider: .openAI, model: "gpt-transcribe", anHour: 0.27, atLeast: 0),
                                  Service(provider: .groq, model: "whisper-large-v3-turbo", anHour: 0.04, atLeast: 10)]

    /// The one the person chose, if any.
    public static func chosen(_ id: String = Preferences.ownKey) -> Service? { services.first { $0.provider.rawValue == id } }
    /// Whether they gave that AI an address of their own in Settings > AI, like a gateway. Its key is for that address, so it isn't
    /// sent to the company.
    public static func ownAddress(_ s: Service, _ address: String? = nil) -> Bool {
        var a = (address ?? Preferences.address(s.provider)).trimmingCharacters(in: .whitespaces)
        while a.hasSuffix("/") { a.removeLast() }
        return !a.isEmpty && a != s.provider.defaultURL
    }
    /// Whether what they say with the shortcut held goes out: chosen, with a key, for the company's own address.
    public static var inUse: Service? { chosen().flatMap { !ownAddress($0) && Keys.has($0.provider) ? $0 : nil } }

    /// Longer than this at once is left to this Mac.
    static let longest: TimeInterval = 120
    /// After it didn't work, this long goes by before it is tried again, so that nobody waits each time for a service that is away.
    static let rest: TimeInterval = 60

    /// What came of it: the words, if they count, and what to tell the person, if anything.
    public struct Heard: Sendable, Equatable { public var words: String?, tell: Said? }

    enum Fail: Error, Equatable {
        case unreachable, key, limit, answer
        func said(_ name: String) -> Said {
            switch self {
            case .unreachable: Said("Couldn’t reach \(name), so this Mac listened instead.")
            case .key: Said("\(name) didn’t accept the key. Check it in Settings > General. This Mac listens until then.")
            case .limit: Said("\(name) says you’ve hit a limit or run out of credit, so this Mac listened instead.")
            case .answer: Said("\(name) couldn’t write that down, so this Mac listened instead.")
            }
        }
    }

    private static let lock = NSLock()
    /// When it last didn't work, and with what, so that a new key or another service is tried at once.
    nonisolated(unsafe) private static var failed: (at: Date, id: String, key: String)?
    nonisolated(unsafe) private static var saidOver = false
    #if DEBUG
    /// A test's own server on this Mac, in the company's place. Nothing is counted then.
    nonisolated(unsafe) public static var pretendURL: String?
    #endif
    public static func forget() { lock.withLock { failed = nil; saidOver = false } }

    /// The words in what was said with the shortcut held. `peak`: the loudest it got. `wanted`: whether anybody still waits for them; what
    /// the service does is paid for all the same, so its cost counts then too.
    public static func hear(_ sound: Voice.Sound, peak: Float, wanted: @escaping @MainActor @Sendable () -> Bool) async -> Heard {
        guard let s = inUse, sound.seconds <= longest, peak >= Talk.faint else { return Heard() }
        #if DEBUG
        if let pretendURL { return await hear(sound, s, key: Keys.get(s.provider), left: nil, language: await language(), url: pretendURL, count: { _ in }, wanted: wanted) }
        #endif
        return await hear(sound, s, key: Keys.get(s.provider), left: Spend.left, language: await language(), wanted: wanted)
    }

    static func hear(_ sound: Voice.Sound, _ s: Service, key: String, left: Double?, language: String?, url: String? = nil,
                     count: @escaping @Sendable (Live.Spent) -> Void = { Spend.record($0) }, wanted: @escaping @MainActor @Sendable () -> Bool) async -> Heard {
        let name = s.provider.short
        guard !key.isEmpty, !lock.withLock({ failed.map { Date().timeIntervalSince($0.at) < rest && $0.id == s.provider.rawValue && $0.key == key } ?? false }) else { return Heard() }
        if let left, left <= 0 {
            let told = lock.withLock { let t = saidOver; saidOver = true; return t }
            return Heard(tell: told ? nil : Said("You’ve reached your spending limit for this month, so this Mac listens. Change the limit in Settings > General."))
        }
        lock.withLock { saidOver = false }
        let r = request(s, url: url ?? s.url, key: key, sound: sound.wav, language: language), wait = 5 + sound.seconds / 5, seconds = sound.seconds
        let answer = Answer()
        // By itself, so that pressing the shortcut again isn't held up.
        Task.detached {
            Cloud.activity?(s.provider)
            let got = await send(r, within: wait)
            if case .success(let b) = got { count(.init(tokens: b.tokens, dollars: max(seconds, s.atLeast) / 3600 * s.anHour)) }
            Cloud.activity?(nil)
            answer.put(got)
        }
        while true {
            if let got = answer.got {
                switch got {
                case .success(let b): lock.withLock { failed = nil }; return Heard(words: b.silent > 0.6 ? nil : counts(b.text))
                case .failure(let why): lock.withLock { failed = (Date(), s.provider.rawValue, key) }; return Heard(tell: why.said(name))
                }
            }
            guard await wanted() else { return Heard() }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
    private final class Answer: @unchecked Sendable {
        private let lock = NSLock(); private var it: Result<Back, Fail>?
        func put(_ r: Result<Back, Fail>) { lock.withLock { it = r } }
        var got: Result<Back, Fail>? { lock.withLock { it } }
    }

    /// The language to name to the service: the one LordMouse listens in. None when it listens for two, as either may have been spoken.
    /// Only codes of two letters are taken. Another one would have the whole request refused.
    static func language() async -> String? {
        guard !Voice.hearsTwo else { return nil }
        return code(await Voice.listeningFor())
    }
    /// Apple calls Norwegian by the name of its written form, and the services know it as "no".
    static func code(_ l: String) -> String? { l == "nb" ? "no" : l.count == 2 ? l : nil }

    // MARK: which of its words count

    /// What such models write down when nobody spoke, and for sounds that aren't speech: a notification's beep comes out as "Beep".
    private static let fill: Set<String> = ["you", "thank you", "thanks", "thank you very much", "thanks for watching", "thank you for watching", "bye", "bye bye", "so", "the",
                                            "i", "oh", "uh", "um", "hmm", "and"]
    private static let sounds: Set<String> = ["beep", "ding", "dong", "bang", "click", "buzz", "boom", "ping", "ring", "tick", "tock", "bleep"]
    /// The same few words over and over, or one letter: a model that got stuck.
    private static func stuck(_ words: [Substring]) -> Bool {
        var run = 0, last: Character = " "
        for c in words.joined(separator: " ") { run = c == last && !c.isNumber ? run + 1 : 1; if run >= 5 { return true }; last = c }
        return words.count >= 6 && Set(words).count * 3 <= words.count
    }

    /// The service's words, if they count without this Mac's. It doesn't say how sure it is of them, so nothing that could be a yes is
    /// taken from it, as that can let something risky happen, nor a word that may be a "stop" heard wrong, nor what is made up from noise.
    static func counts(_ text: String) -> String? {
        // [BLANK_AUDIO], (keyboard clicking), *sighs* and a music note are sounds.
        let t = text.replacingOccurrences(of: #"\[[^\]]*\]|\([^)]*\)|\*[^*]*\*|[♪♫]"#, with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let n = Language.norm(t), words = n.split(separator: " ")
        guard t.contains(where: { $0.isLetter || $0.isNumber }), !fill.contains(n), !stuck(words), words.isEmpty || !words.allSatisfy({ sounds.contains(String($0)) }) else { return nil }
        for said in [t] + [Wake.called(t, busy: false)].compactMap({ $0 }) where Talk.isYes(said) || Talk.nearlyYes(said) || Talk.agrees(said) || Talk.soundsLikeStop(Talk.key(said)) { return nil }
        return t
    }

    // MARK: what goes over the line

    struct Back: Equatable { var text: String, tokens = 0, silent = 0.0 }

    /// The form that carries the sound.
    static func request(_ s: Service, url: String, key: String, sound: Data, language: String?) -> URLRequest {
        let edge = "lordmouse-" + UUID().uuidString
        var body = Data()
        func field(_ name: String, _ value: String) { body += Data("--\(edge)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8) }
        field("model", s.model)
        if s.provider == .openAI {
            field("response_format", "json")
            if let language { field("languages[]", language) }
        } else {
            // The longer answer, which says how likely it is that nobody spoke.
            field("response_format", "verbose_json")
            field("temperature", "0")
            if let language { field("language", language) }
        }
        body += Data("--\(edge)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"said.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8) + sound + Data("\r\n--\(edge)--\r\n".utf8)
        var r = URLRequest(url: URL(string: url)!)
        r.httpMethod = "POST"; r.httpBody = body
        r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        r.setValue("multipart/form-data; boundary=" + edge, forHTTPHeaderField: "Content-Type")
        return r
    }

    static func read(_ d: Data) -> Back? {
        guard let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let text = j["text"] as? String else { return nil }
        // How likely it is that nobody spoke, if it says: the least of any part of it.
        let silent = (j["segments"] as? [[String: Any]])?.compactMap { ($0["no_speech_prob"] as? NSNumber)?.doubleValue }.min() ?? 0
        return Back(text: text.trimmingCharacters(in: .whitespacesAndNewlines), tokens: ((j["usage"] as? [String: Any])?["total_tokens"] as? NSNumber)?.intValue ?? 0, silent: silent)
    }

    static func send(_ r: URLRequest, within seconds: TimeInterval) async -> Result<Back, Fail> {
        guard let (data, status) = try? await Cloud.once(r, within: seconds) else { return .failure(.unreachable) }
        switch status {
        case 200..<300: return read(data).map { .success($0) } ?? .failure(.answer)
        case 401, 403: return .failure(.key)
        case 402, 429: return .failure(.limit)
        default: return .failure(.answer)
        }
    }
}

extension Voice {
    /// Whether it listens for a second language as well.
    static var hearsTwo: Bool { canHearTwo && !Preferences.otherLanguage.isEmpty }

    /// One phrase as it was heard: 16,000 samples a second, in one channel, as a WAV file. Only ever in memory.
    public struct Sound: Sendable {
        let wav: Data, seconds: TimeInterval
        static let rate = 16_000.0

        init?(_ heard: [AVAudioPCMBuffer]) {
            guard let to = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Self.rate, channels: 1, interleaved: true) else { return nil }
            var pcm = Data(), converter: AVAudioConverter?
            // `b` nil: the end, and the converter hands over the last bit that it still has.
            func put(_ b: AVAudioPCMBuffer?) -> Bool {
                guard let converter, let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(b?.frameLength ?? 0) * Self.rate / converter.inputFormat.sampleRate) + 1024) else { return false }
                var given = false
                converter.convert(to: out, error: nil) { _, s in
                    guard let b else { s.pointee = .endOfStream; return nil }
                    if given { s.pointee = .noDataNow; return nil }
                    given = true; s.pointee = .haveData; return b
                }
                if let d = out.int16ChannelData?[0] { pcm.append(Data(bytes: d, count: Int(out.frameLength) * 2)) }
                return true
            }
            for b in heard {
                // Another microphone may have taken over in the middle.
                if converter?.inputFormat != b.format { if converter != nil { _ = put(nil) }; converter = AVAudioConverter(from: b.format, to: to); converter?.primeMethod = .none }
                guard put(b) else { return nil }
            }
            _ = put(nil)
            guard !pcm.isEmpty else { return nil }
            func n<T: FixedWidthInteger>(_ x: T) -> Data { withUnsafeBytes(of: x.littleEndian) { Data($0) } }
            let rate = UInt32(Self.rate)
            var w = Data("RIFF".utf8); w += n(UInt32(36 + pcm.count)); w += Data("WAVEfmt ".utf8); w += n(UInt32(16)); w += n(UInt16(1)); w += n(UInt16(1))
            w += n(rate); w += n(rate * 2); w += n(UInt16(2)); w += n(UInt16(16)); w += Data("data".utf8); w += n(UInt32(pcm.count)); w += pcm
            wav = w; seconds = Double(pcm.count / 2) / Self.rate
        }
    }
}
