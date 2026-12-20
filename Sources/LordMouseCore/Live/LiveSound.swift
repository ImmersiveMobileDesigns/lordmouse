import AVFoundation
import os

// Sound for live voice: the microphone, the speakers, and the gate that keeps LordMouse from hearing itself. Nothing in
// here writes to disk.

extension Live {
    /// The microphone and the speakers of a conversation, both at `rate` samples a second on one channel.
    protocol Room: AnyObject {
        /// Opens both. Throws the reason when there is nothing to hear or to speak with.
        func open() throws(Why)
        /// What the microphone has heard since this was last asked.
        func take() throws(Why) -> [Int16]
        /// The microphone is done for good. What is still being said goes on.
        func deaf()
        func play(_ pcm: [Int16])
        /// How many samples have been heard since the last `quiet`.
        var played: Int { get }
        /// Silence at once. What was still to come is forgotten, and `played` starts again at 0.
        func quiet()
        func close()
    }

    /// How loud a piece of sound is, from 0 to 1.
    static func loud(_ pcm: some Collection<Int16>) -> Float {
        if pcm.isEmpty { return 0 }
        return Float((pcm.reduce(0.0) { $0 + pow(Double($1) / 32768, 2) } / Double(pcm.count)).squareRoot())
    }

    // MARK: what is said

    /// What is being said, piece by piece. Only a little is handed to the speakers ahead of time, so silence really is at once.
    struct Mouth {
        private static let block = rate / 50, ahead = rate / 2
        private let room: any Room
        private var waiting: [Int16] = [], next = 0
        /// Samples given to the speakers since they were last quiet, and how loud each 20 milliseconds of them were.
        private var given = 0, levels: [Float] = []
        /// The answers in what was given: where each one begins, and its name.
        private var parts: [(at: Int, item: String)] = []
        /// When the last sound was heard.
        private var until: Double?
        /// How far it had got when that was last looked at, and when it last got further.
        private var moved: (done: Int, at: Double)

        init(_ room: any Room, now: Double) { self.room = room; moved = (0, now) }

        /// More of the answer called `item`.
        mutating func say(_ item: String, _ pcm: [Int16]) {
            if parts.last?.item != item { parts.append((given + waiting.count - next, item)) }
            waiting += pcm
        }
        /// Hands over what the speakers need next. Called many times a second.
        mutating func goOn(_ now: Double) throws(Why) {
            let done = room.played
            if done != moved.done || !busy(done) { moved = (done, now) }
            // The speakers were unplugged: they take sound, and it goes nowhere.
            else if now - moved.at > 4 { throw .speaker }
            if busy(done) { until = now }
            while next < waiting.count, given < done + Self.ahead {
                let piece = Array(waiting[next..<min(next + Self.block, waiting.count)])
                next += piece.count
                room.play(piece)
                // Short last pieces count as whole ones: the levels are only for the gate.
                let at = given / Self.block
                while levels.count <= at { levels.append(0) }
                levels[at] = max(levels[at], loud(piece))
                given += piece.count
            }
            if next > rate { waiting.removeFirst(next); next = 0 }
        }
        private func busy(_ done: Int) -> Bool { next < waiting.count || done < given }
        /// Whether there is still something to be heard.
        var busy: Bool { busy(room.played) }
        /// How long it has been quiet, or nil if it never spoke.
        func since(_ now: Double) -> Double? { until.map { now - $0 } }

        /// The loudest it has been in the last 400 milliseconds: the microphone hears it a while later than it is played.
        var level: Float {
            let at = min(room.played / Self.block + 1, levels.count)
            return levels[max(0, at - 20)..<max(0, at)].max() ?? 0
        }

        /// Silence, at once. Returns the answer that was cut short and how many milliseconds of it were heard.
        mutating func quiet() -> (item: String, ms: Int)? {
            let done = room.played
            let cut = busy(done) ? parts.last { $0.at <= done }.map { (item: $0.item, ms: (done - $0.at) * 1000 / rate) } : nil
            room.quiet()
            waiting = []; next = 0; levels = []; parts = []; given = 0; moved.done = 0
            return cut
        }
    }

    // MARK: the gate

    /// Decides what of the microphone's sound is the person. While LordMouse talks, the microphone hears that too, or what
    /// macOS left of it: only sound clearly louder than the echo counts then. How loud the echo is, it learns from what comes back.
    struct Gate {
        /// 20 milliseconds of the microphone.
        static let frame = rate / 50
        /// Quieter than this is the room, not a voice.
        private static let floor: Float = 0.02
        /// Pieces it listens to its own echo for, before anybody can talk over it: a third of a second.
        private static let learn = 16
        /// How loud the microphone hears LordMouse, for each bit of loudness it plays.
        private var echo: Float = 0, learnt = 0
        /// Whether each of the last few pieces was louder than the echo.
        private var over: [Bool] = []

        /// 20 milliseconds of microphone while LordMouse talks. `mic` and `out`: how loud each is. True once it is the person talking.
        mutating func person(_ mic: Float, over out: Float) -> Bool {
            if out > 0.01 {
                let ratio = mic / out
                if learnt < Self.learn { learnt += 1; echo = max(echo, ratio) }
                // Louder speakers are followed quickly, softer ones slowly. What is far louder is a voice, and teaches nothing.
                else if ratio > echo, ratio < echo * 1.6 { echo += (ratio - echo) * 0.05 }
                else if ratio < echo { echo += (ratio - echo) * 0.01 }
            }
            over.append(learnt >= Self.learn && mic > max(Self.floor, echo * out * 1.8))
            if over.count > 8 { over.removeFirst() }
            return over.count { $0 } >= 6
        }
        /// It took its own voice for the person's: the echo is louder than it thought.
        mutating func wasEcho() { echo = max(echo * 2, 0.1); over = [] }
        /// LordMouse has gone quiet.
        mutating func rest() { over = [] }
    }

    // MARK: this Mac's microphone and speakers

    /// Samples on their way to the speakers. The sound card fetches them from a thread that may never wait for memory, so
    /// the room for them is there from the start.
    final class Pipe: @unchecked Sendable {
        private let room = UnsafeMutablePointer<Float>.allocate(capacity: Pipe.size)
        private static let size = rate * 2
        private let lock = OSAllocatedUnfairLock()
        private var from = 0, count = 0, taken = 0
        deinit { room.deallocate() }

        func put(_ pcm: [Int16]) {
            lock.lock(); defer { lock.unlock() }
            for s in pcm where count < Self.size { room[(from + count) % Self.size] = Float(s) / 32768; count += 1 }
        }
        /// Fills `out`, with silence where there is nothing to say.
        func fill(_ out: UnsafeMutablePointer<Float>, _ n: Int) {
            lock.lock(); defer { lock.unlock() }
            let some = min(n, count)
            for i in 0..<some { out[i] = room[(from + i) % Self.size] }
            for i in some..<max(some, n) { out[i] = 0 }
            from = (from + some) % Self.size; count -= some; taken += some
        }
        var played: Int { lock.lock(); defer { lock.unlock() }; return taken }
        func clear() { lock.lock(); from = 0; count = 0; taken = 0; lock.unlock() }

        /// What puts it into the sound of an engine.
        func node() -> AVAudioSourceNode {
            AVAudioSourceNode(format: Self.format) { [self] _, _, frames, list in
                for b in UnsafeMutableAudioBufferListPointer(list) { if let d = b.mData?.assumingMemoryBound(to: Float.self) { fill(d, Int(frames)) } }
                return noErr
            }
        }
        static let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1)!
    }

    /// What the microphone hears, brought to `rate` samples a second on one channel.
    final class Catch: @unchecked Sendable {
        private let lock = NSLock()
        private var heard: [Int16] = [], converter: AVAudioConverter?, one: AVAudioFormat?
        private var pieces = 0, silent = true
        private static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(rate), channels: 1, interleaved: true)!

        /// With macOS' echo cancelling there can be many channels: the first is the person, without the echo.
        func hear(_ b: AVAudioPCMBuffer) {
            guard let d = b.floatChannelData?[0], b.frameLength > 0 else { return }
            lock.lock(); defer { lock.unlock() }
            if one?.sampleRate != b.format.sampleRate {
                one = AVAudioFormat(standardFormatWithSampleRate: b.format.sampleRate, channels: 1)
                converter = one.flatMap { AVAudioConverter(from: $0, to: Self.format) }
                converter?.primeMethod = .none
            }
            guard let one, let converter, let mono = AVAudioPCMBuffer(pcmFormat: one, frameCapacity: b.frameLength), let to = mono.floatChannelData?[0],
                  let out = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * Double(rate) / one.sampleRate) + 64) else { return }
            mono.frameLength = b.frameLength
            let step = b.stride
            for i in 0..<Int(b.frameLength) { to[i] = d[i * step]; if d[i * step] != 0 { silent = false } }
            pieces += 1
            var given = false
            converter.convert(to: out, error: nil) { _, s in
                if given { s.pointee = .noDataNow; return nil }
                given = true; s.pointee = .haveData; return mono
            }
            if let p = out.int16ChannelData?[0] { heard.append(contentsOf: UnsafeBufferPointer(start: p, count: Int(out.frameLength))) }
            // Nobody has fetched it for ten seconds: only the latest counts.
            if heard.count > rate * 10 { heard.removeFirst(heard.count - rate * 10) }
        }
        func take() -> [Int16] { lock.lock(); defer { lock.unlock() }; defer { heard = [] }; return heard }
        /// Whether not one sound has come since the start, not even the hiss every microphone has.
        var nothing: Bool { lock.lock(); defer { lock.unlock() }; return pieces == 0 || silent }
        func clear() { lock.lock(); heard = []; pieces = 0; silent = true; converter = nil; one = nil; lock.unlock() }
    }

    /// The microphone and the speakers macOS uses now. When one is plugged in or out, it goes on with what there is then.
    /// macOS takes LordMouse's voice out of what the microphone hears, as in a call. Where it can't, the gate does what it can.
    final class ThisMac: Room, @unchecked Sendable {
        private var engine: AVAudioEngine?, watching: NSObjectProtocol?
        private let pipe = Pipe(), caught = Catch()
        /// Whether macOS takes the echo out, and since when this engine runs.
        private(set) var cancels = true
        private var began = 0.0, listening = true, tapped = false
        private var rebuilt: [Double] = []
        private let lock = NSLock()
        private var changed = false

        func open() throws(Why) {
            guard Voice.hasMicrophone else { throw .microphone }
            do { try start() } catch where cancels { cancels = false; try start() }
        }

        private func start() throws(Why) {
            stop()
            let e = AVAudioEngine()
            // Just asking an engine for its input can turn the microphone on.
            let input = listening ? e.inputNode : nil
            if cancels, let input {
                do { try input.setVoiceProcessingEnabled(true) } catch { throw .microphone }
                // The music or the video the person has on stays as loud as macOS lets it.
                input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
            }
            let voice = pipe.node()
            e.attach(voice)
            e.connect(voice, to: e.mainMixerNode, format: Pipe.format)
            caught.clear()
            watching = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: nil) { [weak self] _ in
                guard let self else { return }
                lock.lock(); changed = true; lock.unlock()
            }
            engine = e
            began = Live.clock()
            if let input {
                let f: AVAudioFormat
                do { f = try Voice.microphoneFormat(input) } catch { stop(); throw .microphone }
                do { try Voice.tap(input, buffer: 1024, format: f, start: { e.prepare(); try e.start() }) { [caught] b, _ in caught.hear(b) } }
                catch { stop(); throw .microphone }
                tapped = true
            } else {
                do { e.prepare(); try e.start() } catch { stop(); throw .speaker }
            }
        }
        private func stop() {
            if let watching { NotificationCenter.default.removeObserver(watching) }
            watching = nil
            guard let e = engine else { return }
            engine = nil
            if tapped { e.inputNode.removeTap(onBus: 0); tapped = false }
            e.stop()
        }

        func take() throws(Why) -> [Int16] {
            let now = Live.clock()
            lock.lock(); let was = changed; changed = false; lock.unlock()
            // macOS stops the engine when a microphone or speaker comes or goes.
            var again = was && engine?.isRunning != true
            // Some microphones give nothing at all with the echo taken out, and work without it.
            if listening, now - began > 5, caught.nothing {
                if cancels { cancels = false; again = true } else if now - began > 10, engine?.isRunning != true { throw .microphone }
            }
            if again {
                rebuilt = rebuilt.filter { now - $0 < 10 } + [now]
                if rebuilt.count > 5 { throw Voice.hasMicrophone ? .speaker : .microphone }
                if listening, !Voice.hasMicrophone { throw .microphone }
                do { try start() } catch where cancels { cancels = false; try start() }
            }
            return listening ? caught.take() : []
        }
        func deaf() {
            guard listening else { return }
            listening = false
            if tapped, let input = engine?.inputNode {
                input.removeTap(onBus: 0); tapped = false
                if input.isVoiceProcessingEnabled { input.isVoiceProcessingInputMuted = true }
            }
            caught.clear()
        }
        func play(_ pcm: [Int16]) { pipe.put(pcm) }
        var played: Int { pipe.played }
        func quiet() { pipe.clear() }
        func close() { stop(); pipe.clear(); caught.clear() }
    }

    /// Seconds that go on while the Mac sleeps, so a conversation doesn't outlive a closed lid.
    static func clock() -> Double { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 }
}
