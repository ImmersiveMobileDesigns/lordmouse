import AVFoundation

/// Listens for "Hey LordMouse" while the person has turned that on. Off by default.
/// A cheap loudness check runs on the microphone; the speech recogniser only runs while someone is talking,
/// and stops as soon as the words don't start with the wake phrase. Everything stays on this Mac; nothing is kept.
public final class Wake: @unchecked Sendable {
    public var onWake: @Sendable (_ rest: String) -> Void = { _ in }
    /// True while a wake phrase is being heard, for the menu bar icon.
    public var onHearing: @Sendable (Bool) -> Void = { _ in }

    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var running = false, paused = false
    private var floor: Float = 0.004            // background noise, learnt as it goes
    private var loud = 0, quiet = 0
    private var preroll: [AVAudioPCMBuffer] = []
    private var voice: Voice?, heard = "", started = Date(), checked = false
    private let work = DispatchQueue(label: "lordmouse.wake")

    public init() {}

    public static var phrase: String {
        get { UserDefaults.standard.string(forKey: "wake.phrase").flatMap { $0.isEmpty ? nil : $0 } ?? "Hey LordMouse" }
        set { UserDefaults.standard.set(newValue, forKey: "wake.phrase") }
    }

    public func start() throws {
        lock.lock(); defer { lock.unlock() }
        guard !running else { return }
        let node = engine.inputNode, f = node.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0 else { throw Voice.Problem.microphone }
        node.installTap(onBus: 0, bufferSize: 2048, format: f) { [weak self] b, _ in self?.work.async { self?.take(b) } }
        engine.prepare()
        try engine.start()
        running = true
    }

    public func stop() {
        lock.lock(); let was = running; running = false; lock.unlock()
        guard was else { return }
        engine.inputNode.removeTap(onBus: 0); engine.stop()
        work.async { self.drop() }
    }

    /// While LordMouse itself is listening or speaking, so it doesn't hear itself.
    public func pause(_ p: Bool) {
        lock.lock(); paused = p; lock.unlock()
        if p { work.async { self.drop() } }
    }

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
        // Give up as soon as the words so far can't be the wake phrase, or nothing is understood in 3 seconds.
        if !Self.compatible(heard, with: Self.phrase) || (heard.isEmpty && seconds > 3) { debug("dropped: “\(heard)”"); drop(); return }
        if !checked, Self.starts(heard, with: Self.phrase) { checked = true; onHearing(true) }
        let pause = Double(quiet) * Double(copy.frameLength) / copy.format.sampleRate
        if pause > 0.9 || seconds > 12 { end() }
    }

    private func begin() {
        let v = Voice()
        v.onText = { [weak self] t in self?.work.async { self?.heard = t } }
        voice = v; heard = ""; started = Date(); checked = false; quiet = 0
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
        let say = onWake
        Task {
            let text = (try? await v.finish()) ?? ""
            self.debug("heard: “\(text)”")
            if Self.starts(text, with: Self.phrase) { say(Self.rest(text, after: Self.phrase)) }
        }
    }

    private func drop() {
        if let v = voice { Task { await v.cancel() } }
        voice = nil; loud = 0; quiet = 0; preroll = []; onHearing(false)
    }

    // MARK: words

    /// The phrase as people say it and as the recogniser writes it: "Hey, Lord Mouse", "hey lordmouse", "Okay LordMouse".
    static func forms(_ phrase: String) -> [[String]] {
        let p = Language.norm(phrase).replacingOccurrences(of: "lordmouse", with: "lord mouse").split(separator: " ").map(String.init)
        var all = [p]
        if p.count > 1, ["hey", "hi", "ok", "okay", "hello"].contains(p[0]) {
            let name = Array(p.dropFirst())
            all += [["hey"] + name, ["hi"] + name, ["ok"] + name, ["okay"] + name, ["hello"] + name, ["a"] + name, name]
        }
        return all
    }
    static func words(_ s: String) -> [String] {
        Language.norm(s).replacingOccurrences(of: "lordmouse", with: "lord mouse").replacingOccurrences(of: "lord mouth", with: "lord mouse")
            .replacingOccurrences(of: "lord s mouse", with: "lord mouse").split(separator: " ").map(String.init)
    }
    /// Could still turn out to be the phrase: what's heard so far matches its start, or the whole phrase came first.
    public static func compatible(_ said: String, with phrase: String) -> Bool {
        let w = words(said)
        return forms(phrase).contains { f in
            let k = min(w.count, f.count)
            if k == 0 { return true }
            // The last word may still be half heard: "Hey, l…" for "Hey, Lord…".
            return Array(w.prefix(k - 1)) == Array(f.prefix(k - 1)) && (w[k - 1] == f[k - 1] || (k == w.count && f[k - 1].hasPrefix(w[k - 1])))
        }
    }
    public static func starts(_ said: String, with phrase: String) -> Bool {
        let w = words(said)
        return forms(phrase).contains { f in w.count >= f.count && Array(w.prefix(f.count)) == f }
    }
    /// What came after the phrase, as said.
    public static func rest(_ said: String, after phrase: String) -> String {
        let w = words(said)
        guard let f = forms(phrase).filter({ w.count >= $0.count && Array(w.prefix($0.count)) == $0 }).max(by: { $0.count < $1.count }) else { return said }
        // Drop as many spoken words as the phrase used, keeping the person's own wording for the rest.
        var parts = said.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var n = 0
        while n < f.count, !parts.isEmpty {
            let x = words(parts.removeFirst())
            n += max(x.count, x.isEmpty ? 0 : 1)
        }
        return parts.joined(separator: " ").trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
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
