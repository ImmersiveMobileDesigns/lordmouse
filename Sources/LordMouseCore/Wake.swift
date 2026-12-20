import AVFoundation

/// Listens for "Hey LordMouse" while the person has turned that on. Off by default.
/// A cheap loudness check runs on the microphone; the speech recogniser only runs while someone is talking,
/// and stops as soon as the words don't start with the wake phrase. Everything stays on this Mac; nothing is kept.
public final class Wake: @unchecked Sendable {
    /// `sure`: how sure the recogniser was, 0 when it doesn't tell. `began`: when they began to say it.
    public var onWake: @Sendable (_ rest: String, _ sure: Float, _ began: Date) -> Void = { _, _, _ in }
    /// A plain stop, while `minding`. `began`: when they began to say it.
    public var onStop: @Sendable (_ began: Date) -> Void = { _ in }
    /// While the person tries the phrase: what was heard instead of it.
    public var onOther: @Sendable (_ heard: String) -> Void = { _ in }
    /// True while a wake phrase is being heard, for the menu bar icon.
    public var onHearing: @Sendable (Bool) -> Void = { _ in }

    private let engine = AVAudioEngine()
    private let microphone: Microphone
    private let lock = NSLock()
    /// `wanted` is what the person chose, `running` whether a microphone is on for it. They differ only while there is no microphone to use.
    private var wanted = false, running = false, paused = false, trying = false
    private var watching: NSObjectProtocol?, retry: DispatchWorkItem?
    private let wait: TimeInterval
    private var floor: Float = 0.004            // background noise, learnt as it goes
    private var loud = 0, quiet = 0
    private var preroll: [AVAudioPCMBuffer] = []
    private var voice: Voice?, heard = "", started = Date(), checked = false
    private var minds = Minds.nothing, minded = Minding(), stoppedAt = Date.distantPast, askedAt = Date.distantPast, mayBeInstead = false
    private let work = DispatchQueue(label: "lordmouse.wake")

    /// The microphone, or what a test puts in its place, so it never listens to anybody.
    struct Microphone {
        var open: (_ heard: @escaping AVAudioNodeTapBlock) throws -> Void
        var close: () -> Void
        var isOn: () -> Bool

        init(open: @escaping (@escaping AVAudioNodeTapBlock) throws -> Void, close: @escaping () -> Void, isOn: @escaping () -> Bool) { self.open = open; self.close = close; self.isOn = isOn }
        init(_ engine: AVAudioEngine) {
            open = { heard in
                let node = engine.inputNode, f = try Voice.microphoneFormat(node)
                try Voice.tap(node, buffer: 2048, format: f, start: { engine.prepare(); try engine.start() }, heard: heard)
            }
            close = { engine.inputNode.removeTap(onBus: 0); engine.stop() }
            isOn = { engine.isRunning }
        }
    }

    public convenience init() { self.init(microphone: nil) }
    /// `wait` is how long until it looks again when there is no microphone.
    init(microphone: Microphone?, wait: TimeInterval = 3) {
        self.microphone = microphone ?? Microphone(engine); self.wait = wait
        // macOS stops the engine when a microphone is plugged in, unplugged or changed. Without this it would never hear again.
        watching = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in self?.microphoneChanged() }
    }
    deinit { if let watching { NotificationCenter.default.removeObserver(watching) }; retry?.cancel() }
    #if DEBUG
    /// For tests: what macOS says when the microphone changes.
    func sayMicrophoneChanged() { NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine) }
    #endif

    public static var phrase: String {
        get { UserDefaults.standard.string(forKey: "wake.phrase").flatMap { $0.isEmpty ? nil : $0 } ?? "Hey LordMouse" }
        set {
            let was = words(phrase)
            UserDefaults.standard.set(newValue, forKey: "wake.phrase")
            if words(phrase) != was { learnt = [] }      // those were for the old one
        }
    }

    /// `waits`: without a microphone it starts as soon as there is one, instead of failing.
    public func start(waits: Bool = false) throws {
        lock.lock(); defer { lock.unlock() }
        guard !wanted else { return }
        do { try open() } catch {
            if !waits { throw error }
            wanted = true; reopen()
            return
        }
        wanted = true
    }

    public func stop() {
        lock.lock(); let was = running
        wanted = false; running = false; retry?.cancel(); retry = nil
        if was { microphone.close() }
        lock.unlock()
        if was { work.async { self.drop() } }
    }

    /// Only with the lock held, like the two below.
    private func open() throws {
        try microphone.open { [weak self] b, _ in self?.work.async { self?.take(b) } }
        running = true
    }
    /// Goes on with the microphone there is now. The phrase was cut off, so what was heard of it doesn't count.
    private func microphoneChanged() {
        lock.lock(); defer { lock.unlock() }
        guard running, !microphone.isOn() else { return }
        microphone.close(); running = false
        work.async { self.drop() }
        reopen()
    }
    /// Until there is one, or the person turns this off. A microphone that was just plugged in can take a moment too.
    private func reopen() {
        guard wanted, !running else { return }
        do { try open(); retry = nil } catch {
            let again = DispatchWorkItem { [weak self] in
                guard let self else { return }
                lock.lock(); defer { lock.unlock() }
                reopen()
            }
            retry = again
            DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: again)
        }
    }

    /// While LordMouse itself is listening or speaking, so it doesn't hear itself.
    public func pause(_ p: Bool) {
        lock.lock(); paused = p; lock.unlock()
        if p { work.async { self.drop() } }
    }

    /// While the person tries the phrase in Setup, everything they say is heard out, so Setup can show what it was. Nothing of it is kept.
    public func tryOut(_ on: Bool) { lock.lock(); trying = on; lock.unlock() }
    private var isTrying: Bool { lock.lock(); defer { lock.unlock() }; return trying }

    /// What a "stop" is for: nothing while no task runs, the task when it comes after the phrase, and any plain "stop" while a task runs that
    /// was asked for out loud. Then everything said in the room is worked out, on this Mac as ever, and nothing of it is kept.
    public enum Minds: Sendable { case nothing, itsName, aloud }
    public func mind(_ what: Minds) { lock.lock(); minds = what; lock.unlock() }
    private var minding: Minds { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(askedAt) < Self.justAsked ? .aloud : minds }

    /// Sound from somewhere other than the microphone, for tests.
    public func hear(_ b: AVAudioPCMBuffer) { work.async { self.take(b) } }

    // MARK: on the work queue

    private func take(_ b: AVAudioPCMBuffer) {
        lock.lock(); let p = paused; lock.unlock()
        guard !p, let copy = Self.copy(b) else { return }
        let level = Self.rms(copy)
        if voice == nil {
            preroll.append(copy); if preroll.count > 8 { preroll.removeFirst() }      // about a third of a second before speech
            if level > max(floor * 3.5, 0.006) { loud += 1 } else { loud = 0; floor = floor * 0.995 + level * 0.005 }
            if loud >= 2 { begin() }
            return
        }
        voice?.feed(copy)
        quiet = level > max(floor * 2.5, 0.005) ? 0 : quiet + 1
        let seconds = Date().timeIntervalSince(started)
        let pause = Double(quiet) * Double(copy.frameLength) / copy.format.sampleRate, minding = minding
        if !isTrying, minding == .aloud || (minding == .itsName && checked), minded.hears(heard, quiet: pause > 0.3) {
            debug("stop: “\(heard)”")
            lock.lock(); stoppedAt = Date(); lock.unlock()
            onStop(started.addingTimeInterval(-0.3))
        }
        // Give up as soon as the words so far can't be the wake phrase, or nothing is understood in 3 seconds. Not what may be a stop, or what
        // to do instead of what was just stopped.
        if (!isTrying && minding != .aloud && !minded.stopped && !mayBeInstead && !Self.compatible(heard, with: Self.phrase)) || (heard.isEmpty && seconds > 3) { debug("dropped: “\(heard)”"); drop(); return }
        if !checked, Self.starts(heard, with: Self.phrase) { checked = true; onHearing(true) }
        if pause > 0.9 || seconds > 12 { end() }
    }

    private func begin() {
        let v = Voice(both: false)
        v.onText = { [weak self] t in self?.work.async { self?.heard = t } }
        voice = v; heard = ""; started = Date(); checked = false; quiet = 0; minded = Minding()
        lock.lock(); mayBeInstead = Date().timeIntervalSince(stoppedAt) < Self.insteadFor; lock.unlock()
        let early = preroll; preroll = []
        let sem = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var ok = false
        Task { do { try await v.begin(hints: ["LordMouse", Self.phrase]); ok = true } catch { self.debug("couldn't listen: \(error.localizedDescription)") }; sem.signal() }
        sem.wait()
        debug("speech started")
        guard ok else { voice = nil; return }
        early.forEach(v.feed)
    }

    private func debug(_ s: @autoclosure () -> String) {
        #if DEBUG
        if ProcessInfo.processInfo.environment["LORDMOUSE_DEBUG_WAKE"] != nil { FileHandle.standardError.write(Data(("wake: " + s() + "\n").utf8)) }
        #endif
    }

    private func end() {
        guard let v = voice else { return }
        voice = nil; loud = 0; onHearing(false)
        let say = onWake, other = isTrying ? onOther : nil, began = started.addingTimeInterval(-0.3)      // with the sound kept from before it
        let halted = minded.stopped, after = mayBeInstead
        Task {
            let text = (try? await v.finish()) ?? ""
            self.debug("heard: “\(text)”")
            if Self.starts(text, with: Self.phrase) {
                let rest = Self.rest(text, after: Self.phrase)
                // That one has counted already.
                if halted, Talk.pastTheStop(rest) == nil, Talk.saysStop(rest) { return }
                lock.withLock { if Talk.holdsBack(rest) { stoppedAt = Date() } else if !rest.isEmpty { askedAt = Date() } }
                say(rest, v.sure, began)
            } else if other == nil, halted || after, let more = Self.instead(text, afterStop: after && !halted, english: await v.heardIn() == "en") {
                lock.withLock { askedAt = Date() }
                say(more, v.sure, began)
            } else if !text.isEmpty { other?(text) }
        }
    }

    private func drop() {
        if let v = voice { Task { await v.cancel() } }
        voice = nil; loud = 0; quiet = 0; preroll = []; onHearing(false)
    }

    // MARK: the name

    /// What the person calls LordMouse. "Hey" goes in front by itself, and nothing typed means LordMouse.
    public static var name: String {
        get {
            let p = phrase.split(separator: " ").map(String.init)
            return p.count > 1 && greetings.contains(Language.norm(p[0])) ? p.dropFirst().joined(separator: " ") : phrase
        }
        set {
            var w = newValue.split(whereSeparator: \.isWhitespace).map(String.init)
            if w.count > 1, greetings.contains(Language.norm(w[0])) { w.removeFirst() }      // they typed "Hey Luna"
            let n = String(w.joined(separator: " ").prefix(30)), plain = words(n).joined()
            phrase = plain.isEmpty || plain == "lordmouse" ? "" : "Hey " + n
        }
    }

    /// The name the person gave it, or nothing while it's LordMouse.
    /// What to put in front of words so that they are surely for LordMouse. A name of the person's own needs its "Hey": see `called`.
    public static var byName: String { ownName.isEmpty ? "LordMouse" : phrase }
    public static var ownName: String { let n = name; return words(n) == ["lord", "mouse"] ? "" : n }

    /// How the recogniser writes the phrase when this person says it, such as "hey seersha" for "Hey Saoirse". Only what they said yes to.
    public static var learnt: [String] {
        get { UserDefaults.standard.stringArray(forKey: "wake.heard") ?? [] }
        set { UserDefaults.standard.set(newValue.isEmpty ? nil : Array(newValue.suffix(4)), forKey: "wake.heard") }
    }
    /// Whether these words could stand for the phrase. Not one short word, or a whole sentence: LordMouse would wake up by mistake.
    public static func canLearn(_ heard: String) -> Bool {
        let w = words(heard), t = w.joined()
        if RiskWords.isJoined(t) { return (4...14).contains(t.count) }
        return (2...5).contains(w.count) && t.count >= 5
    }
    public static func learn(_ heard: String) {
        let t = words(heard).joined(separator: " ")
        if canLearn(heard), !learnt.contains(t) { learnt.append(t) }
    }

    // MARK: words

    /// "Hey", as people say it and as recognisers write it.
    static let greetings: Set<String> = ["hey", "hi", "ok", "okay", "hello", "hallo", "hola", "oye", "ciao", "salut", "olá", "oi", "hé", "hè", "ehi", "ei", "hej",
                                         "हे", "अरे", "हाय", "हेय", "હે", "અરે", "હાય", "ヘイ", "ねえ", "ねぇ", "헤이", "嘿", "嗨", "你好", "ہے", "хей"]
    /// LordMouse's own name in other letters, and the ways recognisers write it.
    private static let spellings = ["lordmouse", "lord mouth", "lord mause", "lord mice", "lord s mouse", "lords mouse", "लॉर्डमाउस", "लॉर्ड माउस", "लार्ड माउस", "लोर्ड माउस", "लॉर्ड माउज", "લોર્ડમાઉસ", "લોર્ડ માઉસ", "લૉર્ડ માઉસ", "ロードマウス", "로드마우스", "로드 마우스", "罗德鼠标"].map { (Language.norm($0), RiskWords.isJoined($0)) }

    /// The phrase as people say it and as the recogniser writes it: "Hey, Lord Mouse", "hey lordmouse", "Okay LordMouse".
    static func forms(_ phrase: String, also: [String] = learnt) -> [[String]] {
        let p = words(phrase)
        var all = [p] + also.map(words)
        if p.count > 1, greetings.contains(p[0]) {
            let name = Array(p.dropFirst())
            // "ヘイ" goes with a name in those letters. With "Luna" it could never be told from other words.
            let together = name == ["lord", "mouse"] || RiskWords.isJoined(name.joined())
            all += greetings.filter { together || !RiskWords.isJoined($0) }.map { [$0] + name }
            // Nobody says "Lord Mouse" by chance. "Luna" alone is somebody's cat.
            if name == ["lord", "mouse"] { all += [["a"] + name, name] }
        }
        return all.filter { !$0.isEmpty }
    }
    static func words(_ s: String) -> [String] {
        var t = " \(Language.norm(s)) "
        for (o, joined) in spellings where t.contains(o) { t = joined ? t.replacingOccurrences(of: o, with: " lord mouse ") : t.replacingOccurrences(of: " \(o) ", with: " lord mouse ") }
        var w = t.split(separator: " ").map(String.init)
        // "OK, load mouse": only after a greeting, see `nearly`.
        if let g = w.first, greetings.contains(g), let n = nearly.first(where: { t.contains(" \($0) ") }), let r = t.range(of: " \(n) ") { w = t.replacingCharacters(in: r, with: " lord mouse ").split(separator: " ").map(String.init) }
        return w
    }
    /// Japanese, Korean and Chinese put no space after the name, and the recogniser may write it in either kana.
    private static func joined(_ w: [String]) -> String { let t = w.joined(); return t.applyingTransform(.hiraganaToKatakana, reverse: false) ?? t }
    /// Could still turn out to be the phrase: what's heard so far matches its start, or the whole phrase came first.
    public static func compatible(_ said: String, with phrase: String) -> Bool {
        let w = words(said)
        if w.isEmpty || (isOwn(phrase) && mayBeNearly(said)) { return true }
        return forms(phrase).contains { f in
            if RiskWords.isJoined(f.joined()) { let t = joined(w), j = joined(f); return t.hasPrefix(j) || (t.count < j.count && (t.count < 3 || t.first == j.first)) }
            let k = min(w.count, f.count)
            // The last word may still be half heard: "Hey, l…" for "Hey, Lord…".
            return Array(w.prefix(k - 1)) == Array(f.prefix(k - 1)) && (w[k - 1] == f[k - 1] || (k == w.count && f[k - 1].hasPrefix(w[k - 1])))
        }
    }
    private static func matches(_ w: [String], _ f: [String]) -> Bool {
        RiskWords.isJoined(f.joined()) ? joined(w).hasPrefix(joined(f)) : w.count >= f.count && Array(w.prefix(f.count)) == f
    }
    public static func starts(_ said: String, with phrase: String) -> Bool { starts(said, with: phrase, also: learnt) }
    static func starts(_ said: String, with phrase: String, also: [String]) -> Bool {
        let w = words(said)
        return forms(phrase, also: also).contains { matches(w, $0) } || (isOwn(phrase) && heldBack(said) != nil)
    }
    /// What came after the phrase, as said.
    public static func rest(_ said: String, after phrase: String) -> String { rest(said, after: phrase, also: learnt) }
    static func rest(_ said: String, after phrase: String, also: [String]) -> String {
        let w = words(said)
        guard let f = forms(phrase, also: also).filter({ matches(w, $0) }).max(by: { $0.joined().count < $1.joined().count }) else { return (isOwn(phrase) ? heldBack(said) : nil) ?? said }
        // The shortest beginning that already holds all of the phrase; the rest keeps the person's own wording.
        let together = RiskWords.isJoined(f.joined())
        for i in said.indices {
            let end = said.index(after: i)
            if end < said.endIndex, said[end].isLetter || said[end].isNumber, !together, !RiskWords.isJoined(String(said[..<end])) { continue }
            if matches(words(String(said[..<end])), f) { return trimmed(said[end...]) }
        }
        return ""
    }

    static func rms(_ b: AVAudioPCMBuffer) -> Float {
        guard let d = b.floatChannelData?[0], b.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(b.frameLength) { sum += d[i] * d[i] }
        return (sum / Float(b.frameLength)).squareRoot()
    }
    static func copy(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let c = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength) else { return nil }
        c.frameLength = b.frameLength
        let n = Int(b.format.channelCount), frames = Int(b.frameLength)
        if let s = b.floatChannelData, let d = c.floatChannelData {
            for ch in 0..<n { d[ch].update(from: s[ch], count: frames) }
        } else { return nil }
        return c
    }
}
