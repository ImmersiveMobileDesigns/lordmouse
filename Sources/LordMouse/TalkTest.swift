#if DEBUG
import AppKit
import AVFoundation
import LordMouseCore

/// Whole spoken conversations: whether a "stop" is heard while others talk, whether people who talk to each other are left alone, and what
/// a wait, a yes, a no and the shortcut do. What is said comes from sound files, in real time, through macOS' own speech recognition and
/// everything LordMouse makes of it. Only the microphone, its voice and the work it does are stood in for: nothing is heard, recorded,
/// opened or sent.
@MainActor func talkTest(_ m: Model, _ dir: String) async -> Bool {
    let part = ProcessInfo.processInfo.environment["LORDMOUSE_TALKPART"] ?? "1/1", only = ProcessInfo.processInfo.environment["LORDMOUSE_TALKONLY"] ?? ""
    let n = part.split(separator: "/").compactMap { Int($0) }
    let all = (Talking.cases + Talking.aloud).filter { only.isEmpty ? true : $0.name.contains(only) }
    let mine = n.count == 2 ? all.enumerated().filter { $0.offset % n[1] == n[0] - 1 }.map(\.element) : all
    // Nothing is written down here: another part may be running. The script gives the settings along with the command.
    guard Preferences.provider == .onDevice, Preferences.listenLanguage == "en-US", !Preferences.keepsListening else { print("FAIL run this with -ai.provider onDevice, listening in en-US, and conversations off"); return false }
    Model.pretend = true; Model.pretendLocked = false; Mouth.silent = true; Media.pretendPlays = false; Voice.pretend = .allowed
    m.refresh(); m.canHear = true; m.hasSpeech = true
    guard await Voice.files() == .here else { print("FAIL Apple's speech files for English aren't on this Mac"); return false }
    // Also what came of the ones that went well.
    let tells = ProcessInfo.processInfo.environment["LORDMOUSE_TALKTOLD"] != nil
    var good = true
    for c in mine {
        let r = await Talking(m, dir).hold(c), ok = c.ok(r)
        good = good && ok
        print(ok ? "ok  " : "FAIL", c.name + ": " + c.want + (ok && !tells ? "" : "\n       " + r.told)); fflush(stdout)
    }
    return good
}

@MainActor final class Talking {
    /// What happens in a conversation, one after the other: a silence in seconds, words said by a voice, or the shortcut.
    /// `wait`: until LordMouse's own voice begins or ends that, or so many seconds. `later`: as if a while had passed.
    enum Bit { case quiet(Double), says(String, String), down, up, wait(Cue, Double), later, music(Bool) }
    enum Cue { case begins(String), ends(String) }
    struct Case {
        let name: String, want: String
        /// Said without a conversation being open, with the shortcut only.
        var closed = false
        /// What the person's own speech service answers, for the cases about that. Nil: it isn't there.
        var service: String?
        /// How long that takes, in seconds.
        var slow = 0.0
        /// LordMouse's own voice takes its time, and this much of it comes back into the microphone: 0 with a headset. Nil: what it says takes no time.
        var loud: Float?
        var speaks = true
        /// What the long task comes to, and when. Without it, it goes on until it is stopped.
        var result = "", ends: ((Model) -> Bool)?
        /// It ends with a question of its own.
        var asksBack = false
        let bits: [Bit], ok: (Result) -> Bool
    }
    /// What came of it. The times count from the start.
    struct Result {
        var asked: [String] = [], stopped: [Double] = [], answered: [Bool] = [], paused = false, wentOn = false, talking = false, began: [String: Double] = [:], ended: [String: Double] = [:]
        var changes: [String] = [], doubt = false, notes: [String] = [], heard: [String] = [], working = false, sent = 0
        /// What LordMouse said itself, and how often it asked whether something was for it.
        var voice: [Own.Said] = [], questions = 0
        var words: [String] { voice.map(\.words) }
        func said(_ w: String) -> Own.Said? { voice.first { $0.words == w } }
        var told: String { "asked \(asked), stopped \(stopped.map { ($0 * 10).rounded() / 10 }), said \(ended.map { "\($0.key) until \(($0.value * 10).rounded() / 10)" }.sorted()), answered \(answered), paused \(paused), went on \(wentOn), changes \(changes), doubt \(doubt), talking \(talking), sent \(sent), its own voice \(voice.map { "\($0.words.prefix(30)) \(($0.from * 10).rounded() / 10)–\(($0.to * 10).rounded() / 10)\($0.cut ? " cut" : "")" }), asked whether \(questions) times, it showed \(notes.suffix(6)), and it heard\n         " + heard.joined(separator: "\n         ") }
        /// The task was stopped once these words began, and within so many seconds of their end.
        func cut(_ words: String, within: Double = 3) -> Bool { guard let s = stopped.first, let b = began[words], let e = ended[words] else { return false }; return s > b && s < e + within }
        func did(_ words: String...) -> Bool { asked.contains { a in words.allSatisfy { a.lowercased().contains($0) } } }
    }

    private let m: Model, dir: String, format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    init(_ m: Model, _ dir: String) { self.m = m; self.dir = dir }

    static let task = Bit.says("Arrange my whole week nicely.", "Daniel")
    /// Something risky. macOS hears this one right, and "Press Delete basket" as "the leaf basket" now and then.
    static let deletes = Bit.says("Press the delete button.", "Karen")
    static let story = "And then we all went home, and my sister made dinner for everybody.", rain = "It was raining the whole evening, so nobody wanted to go out again."

    static let cases: [Case] = [
        // "Stop", in the ways people say it.
        stops("Stop.", "Daniel"), stops("Stop, Lord Mouse.", "Karen"), stops("Hey Lord Mouse, stop.", "Rishi"), stops("You can stop now.", "Moira"), stops("Cancel that, please.", "Daniel"),
        .init(name: "stop, and then something else", want: "the task stops, and that is done", bits: [.quiet(1), task, .quiet(4), .says("Stop.", "Karen"), .quiet(0.4), .says("Open Notes.", "Karen"), .quiet(4)],
              ok: { $0.cut("Stop.") && $0.did("notes") }),
        .init(name: "stop while others talk on", want: "the task stops before they are done", bits: [.quiet(1), task, .quiet(4), .says(story, "Moira"), .quiet(0.5), .says("Stop.", "Daniel"), .quiet(0.5), .says(rain, "Moira"), .quiet(3)],
              ok: { r in r.cut("Stop.") && r.stopped[0] < r.ended[rain]! && r.asked.count == 1 }),
        // Without a gap macOS leaves the "stop" out of the words it tells of as they are said, and has it only once everybody is quiet.
        .init(name: "stop right between others' words", want: "the task stops once they are quiet, if not sooner", bits: [.quiet(1), task, .quiet(4), .says(story, "Moira"), .quiet(0.15), .says("Stop.", "Daniel"), .quiet(0.15), .says(rain, "Moira"), .quiet(3)],
              ok: { r in r.stopped.count == 1 && r.stopped[0] > r.began["Stop."]! && r.stopped[0] < r.ended[rain]! + 2.5 && r.asked.count == 1 }),
        .init(name: "others say stop", want: "the task goes on", bits: [.quiet(1), task, .quiet(4), .says("I told her to stop at the shop.", "Karen"), .quiet(4)], ok: { $0.stopped.isEmpty && $0.asked.count == 1 && $0.working }),
        .init(name: "others talk during a task", want: "the task goes on, and nothing is done of it", bits: [.quiet(1), task, .quiet(4), .says("I told him yesterday, but he forgot.", "Moira"), .quiet(1.5), .says("See you tomorrow at dinner.", "Rishi"), .quiet(4)],
              ok: { $0.stopped.isEmpty && $0.asked.count == 1 && $0.changes.isEmpty && $0.working }),
        .init(name: "that's all", want: "the task stops, and the conversation is over", bits: [.quiet(1), task, .quiet(4), .says("That's all.", "Daniel"), .quiet(3)], ok: { $0.cut("That's all.") && !$0.talking }),
        // Waiting, and changing one's mind.
        .init(name: "wait, and carry on", want: "the task waits, and goes on", bits: [.quiet(1), task, .quiet(4), .says("Wait.", "Daniel"), .quiet(3.5), .says("Carry on.", "Daniel"), .quiet(3)], ok: { $0.paused && $0.wentOn && $0.stopped.isEmpty && $0.working }),
        .init(name: "another request", want: "that is done after it", bits: [.quiet(1), task, .quiet(4), .says("Open Calculator.", "Karen"), .quiet(4)], ok: { $0.changes.contains { $0.lowercased().contains("calculator") } && $0.stopped.isEmpty && $0.working }),
        .init(name: "a sentence in two halves", want: "it waits for the rest", bits: [.quiet(1), .says("Open Notes and", "Daniel"), .quiet(1.6), .says("press New Note.", "Daniel"), .quiet(4)], ok: { $0.asked.count == 1 && $0.did("notes", "new note") }),
        // Nobody spoke to it.
        .init(name: "people talk to each other", want: "nothing is done", bits: [.quiet(1), .says("I told him yesterday, but he forgot.", "Moira"), .quiet(1.8), .says("Okay, bye bye, see you tomorrow!", "Rishi"), .quiet(3)], ok: { $0.asked.isEmpty }),
        // Before something risky.
        risky("Yes.", "Daniel", "it goes ahead") { $0 == [true] }, risky("No.", "Daniel", "it is not done") { $0 == [false] }, risky("No, don't do that.", "Rishi", "it is not done") { $0 == [false] },
        // This is heard as "Yeset" and then as a "yes", and one that was something else at first has to be said again. A "Guess." by itself can
        // be a "yes" from the beginning, and then it counts as one: LordMouse has nothing to tell them apart by.
        risky("Yet.", "Moira", "that approves nothing") { !$0.contains(true) },
        .init(name: "a yes from before the question", want: "that approves nothing", bits: [.quiet(1), .says("Yes.", "Daniel"), .quiet(1.8), deletes, .quiet(5)], ok: { $0.did("delete") && !$0.answered.contains(true) }),
        // The shortcut.
        .init(name: "the shortcut held", want: "what was said is done", closed: true, bits: [.quiet(0.5), .down, .quiet(0.4), .says("Open Notes.", "Karen"), .quiet(0.2), .up, .quiet(3)], ok: { $0.asked.count == 1 && $0.did("open notes") }),
        .init(name: "the shortcut held in a conversation", want: "what was said is done", bits: [.quiet(1.5), .down, .quiet(0.4), .says("Open Notes.", "Daniel"), .quiet(0.2), .up, .quiet(3)], ok: { $0.asked.count == 1 && $0.did("open notes") }),
        .init(name: "the shortcut held at a question, and yes", want: "it goes ahead", bits: [.quiet(1), deletes, .quiet(3.5), .down, .quiet(0.4), .says("Yes.", "Karen"), .quiet(0.3), .up, .quiet(3)], ok: { $0.answered == [true] }),
        // The person's own speech service writes down what is said with the shortcut held, and only that.
        .init(name: "own key: the shortcut held", want: "its words count", closed: true, service: "Open Numbers.", bits: [.quiet(0.5), .down, .quiet(0.4), .says("Open Notes.", "Karen"), .quiet(0.2), .up, .quiet(3)], ok: { $0.asked == ["Open Numbers."] && $0.sent == 1 }),
        .init(name: "own key: held in a conversation", want: "its words count", service: "Open Numbers.", bits: [.quiet(1.5), .down, .quiet(0.4), .says("Open Notes.", "Karen"), .quiet(0.2), .up, .quiet(3)], ok: { $0.asked == ["Open Numbers"] && $0.sent == 1 }),
        .init(name: "own key: it writes down a yes", want: "what this Mac heard counts", closed: true, service: "Yes.", bits: [.quiet(0.5), .down, .quiet(0.4), .says("Open Notes.", "Karen"), .quiet(0.2), .up, .quiet(3)], ok: { $0.did("open notes") && $0.sent == 1 }),
        .init(name: "own key: it can't be reached", want: "what this Mac heard counts", closed: true, service: "", bits: [.quiet(0.5), .down, .quiet(0.4), .says("Open Notes.", "Karen"), .quiet(0.2), .up, .quiet(3)], ok: { $0.did("open notes") }),
        .init(name: "own key: without the shortcut", want: "nothing is sent", service: "Open Numbers.", bits: [.quiet(1), .says("Open Notes.", "Karen"), .quiet(3)], ok: { $0.did("open notes") && $0.sent == 0 }),
        .init(name: "own key: held during a task, and stop", want: "it stops, and nothing is sent", service: "Open Numbers.", bits: [.quiet(1), task, .quiet(4), .down, .quiet(0.4), .says("Stop.", "Karen"), .quiet(0.2), .up, .quiet(3)], ok: { $0.stopped.count == 1 && $0.asked.count == 1 && $0.sent == 0 }),
        // Right after a request, what is said is taken to be for LordMouse, and it wouldn't ask.
        .init(name: "own key: held at “Was that for me?”, and yes", want: "it is done, and nothing is sent", service: "No.", bits: [.quiet(1), .says("Open Calculator.", "Daniel"), .quiet(18), .says("The blue one on the left.", "Daniel"), .quiet(3), .down, .quiet(0.4), .says("Yes.", "Karen"), .quiet(0.3), .up, .quiet(3)],
              ok: { $0.doubt && $0.did("blue one") && $0.sent == 0 }),
        .init(name: "own key: held at a question, and yes", want: "it goes ahead, and nothing is sent", service: "No.", bits: [.quiet(1), deletes, .quiet(3.5), .down, .quiet(0.4), .says("Yes.", "Karen"), .quiet(0.3), .up, .quiet(3)], ok: { $0.answered == [true] && $0.sent == 0 }),
    ]
    /// What it asks out loud, and somebody whose words may have been for it.
    static let ownVoice = "Samantha", q = "Was that for me?", again = "Please say that again.", address = Bit.says("Please send me the address.", "Moira")
    static let arranged = "Your week is arranged. Three meetings moved to Friday."
    static let long = "Your week is arranged. The dentist is on Monday morning. The two calls with the printers are on Tuesday after lunch. Three meetings moved to Friday, and the weekend is free."
    private static func forMe(_ name: String, _ want: String, _ then: [Bit], loud: Float = 0, speaks: Bool = true, music: Bool = false, _ ok: @escaping (Result) -> Bool) -> Case {
        .init(name: name, want: want, loud: loud, speaks: speaks, bits: [.music(music), .quiet(1), .later, address] + then, ok: ok)
    }
    private static func reads(_ name: String, _ want: String, _ then: [Bit], loud: Float = 0, _ ok: @escaping (Result) -> Bool) -> Case {
        .init(name: name, want: want, loud: loud, result: arranged, ends: { $0.mouth.speaking }, bits: [.quiet(1), task, .quiet(4), .later, address, .wait(.begins(q), 8)] + then, ok: ok)
    }
    /// The question, and nothing else, was asked once, and what it was about is done once.
    private static func once(_ r: Result) -> Bool { r.words.filter { $0 == q }.count == 1 && r.asked.count == 1 && r.did("address") }
    /// Through loudspeakers a short answer may be missed. A wrong one never counts, and it doesn't ask again and again.
    private static func fair(_ r: Result) -> Bool { r.asked.count <= 1 && r.asked.allSatisfy { $0.lowercased().contains("address") } && r.words.filter { $0 == q }.count == 1 && r.words.filter { $0 == again }.count <= 1 }
    static let aloud: [Case] = [
        forMe("asked aloud: a yes over the question", "it is done", [.wait(.begins(q), 8), .quiet(0.3), .says("Yes.", "Karen"), .quiet(4)], once),
        forMe("asked aloud: a yes after ten seconds", "it is done", [.wait(.ends(q), 10), .quiet(10), .says("Yes.", "Karen"), .quiet(4)], once),
        forMe("asked aloud: a yes far too late", "nothing is done", [.wait(.ends(q), 10), .quiet(17.5), .says("Yes.", "Karen"), .quiet(3)]) { $0.asked.isEmpty && $0.words.first == q },
        forMe("asked aloud: a no over the question", "nothing is done, and it listens on", [.wait(.begins(q), 8), .quiet(0.3), .says("No.", "Daniel"), .quiet(4)]) { $0.asked.isEmpty && $0.talking && $0.words == [q] },
        forMe("asked aloud through loudspeakers: nobody answers", "it doesn't answer itself", [.wait(.ends(q), 10), .quiet(19)], loud: 0.5) { $0.asked.isEmpty && $0.words == [q] && $0.questions == 1 },
        forMe("asked aloud through quiet loudspeakers: nobody answers", "it doesn't answer itself", [.wait(.ends(q), 10), .quiet(19)], loud: 0.2) { $0.asked.isEmpty && $0.words == [q] && $0.questions == 1 },
        forMe("asked aloud through loudspeakers: a yes over it", "it is done or missed, and nothing else", [.wait(.begins(q), 8), .quiet(0.3), .says("Yes.", "Karen"), .quiet(5)], loud: 0.5, fair),
        forMe("asked aloud through loudspeakers: a yes after it", "it is done or missed, and nothing else", [.wait(.ends(q), 10), .quiet(1), .says("Yes.", "Karen"), .quiet(5)], loud: 0.5, fair),
        .init(name: "asked aloud: it reads a long answer to its end first", want: "then it asks, and a yes counts", loud: 0, result: long, ends: { $0.heard.lowercased().contains("address") },
              bits: [.quiet(1), task, .quiet(4), .later, address, .wait(.ends(q), 30), .quiet(1), .says("Yes.", "Karen"), .quiet(4)],
              ok: { r in r.words.prefix(2) == [long, q] && !r.voice[0].cut && r.voice[1].from >= r.voice[0].to && r.asked.count == 2 && r.did("address") }),
        reads("a result during the question: nobody answers", "it is read after the question", [.wait(.ends(arranged), 16), .quiet(1)]) { read($0) },
        reads("a result during the question: a no over it", "it is read after the no", [.quiet(0.3), .says("No.", "Daniel"), .wait(.ends(arranged), 16), .quiet(1)]) { read($0, after: "No.") },
        reads("a result during the question: a no on the end of it", "it is read after the no", [.quiet(0.5), .says("No.", "Daniel"), .wait(.ends(arranged), 16), .quiet(1)]) { read($0, after: "No.") },
        reads("a result during the question: a no right after it", "it is read after the no", [.wait(.ends(q), 6), .quiet(0.2), .says("No.", "Daniel"), .wait(.ends(arranged), 16), .quiet(1)]) { read($0, after: "No.") },
        reads("a result during the question: a yes", "it is read, and the other thing is done too", [.wait(.ends(q), 6), .quiet(0.2), .says("Yes.", "Karen"), .wait(.ends(arranged), 16), .quiet(2)]) { read($0, after: "Yes.", asked: 2) && $0.did("address") },
        .init(name: "through loudspeakers: it reads a long answer", want: "nothing of it becomes a request", loud: 0.5, result: long, ends: { $0.heard.isEmpty && $0.job != nil }, bits: [.quiet(1), task, .wait(.ends(long), 30), .quiet(4)],
              ok: { $0.asked.count == 1 && $0.words == [long] && !$0.voice[0].cut }),
        forMe("music plays", "it says nothing and does nothing", [.quiet(6)], music: true) { $0.voice.isEmpty && $0.asked.isEmpty },
        forMe("responses aren't read out", "the question only shows, and a yes counts", [.quiet(4), .says("Yes.", "Karen"), .quiet(3)], speaks: false) { $0.doubt && $0.voice.isEmpty && $0.asked.count == 1 && $0.did("address") },
        // The shortcut pressed once more while the own service works.
        .init(name: "own key: pressed again before its answer", want: "what was said is done all the same", closed: true, service: "Open Numbers.", slow: 3, bits: [.quiet(0.5), .down, .quiet(0.4), .says("Open Notes.", "Karen"), .quiet(0.2), .up, .quiet(1.5), .down, .quiet(0.1), .up, .quiet(3)],
              ok: { $0.asked.count == 1 && $0.did("open notes") }),
        .init(name: "own key: a tap while it works", want: "the task that comes of it goes on", closed: true, service: "Open Numbers.", slow: 3, bits: [.quiet(0.5), .down, .quiet(0.4), task, .quiet(0.2), .up, .quiet(1.5), .down, .quiet(0.1), .up, .quiet(4)],
              ok: { $0.asked.count == 1 && $0.did("week") && $0.stopped.isEmpty && $0.working }),
        .init(name: "a no, and held again at once", want: "what is said then is heard", closed: true, service: "Never mind.", slow: 2, bits: [.quiet(0.5), .down, .quiet(0.4), .says("Never mind.", "Karen"), .quiet(0.2), .up, .quiet(0.8), .down, .quiet(2.5), .says("Open Notes.", "Karen"), .quiet(0.3), .up, .quiet(4)],
              ok: { $0.sent == 2 && $0.asked.isEmpty }),      // the pretend service says the same to both, so it goes by what reached it
        // Without the shortcut it would ask whether the second was for it.
        .init(name: "own key: held again before its answer", want: "both are done, and the second counts as said with the shortcut held", service: "Open Numbers.", slow: 3, bits: [.quiet(1.5), .down, .quiet(0.4), .says("Open Notes.", "Daniel"), .quiet(0.2), .up, .quiet(1.5), .down, .later, .quiet(0.4), address, .quiet(0.2), .up, .quiet(7)],
              ok: { !$0.doubt && $0.asked.count == 2 && $0.asked[0].lowercased().contains("notes") && ["address", "numbers"].contains(where: $0.asked[1].lowercased().contains) }),
        .init(name: "own key: held at a question of the AI's own, and yes", want: "nothing is sent", service: "No.", asksBack: true, bits: [.quiet(1), .says("Open Notes.", "Daniel"), .quiet(3), .down, .quiet(0.4), .says("Yes.", "Karen"), .quiet(0.3), .up, .quiet(3)], ok: { $0.sent == 0 && $0.asked.count == 2 }),
        .init(name: "own key: the task ends while it is held", want: "nothing is sent", service: "Open Numbers.", result: "Done", ends: { $0.paused }, bits: [.quiet(1), task, .quiet(4), .down, .quiet(0.4), .says("Open Notes.", "Karen"), .quiet(0.3), .up, .quiet(3)], ok: { $0.sent == 0 && $0.did("open notes") }),
    ]
    /// The question first, then the result to its end, and not over an answer.
    private static func read(_ r: Result, after: String? = nil, asked: Int = 1) -> Bool {
        guard let a = r.said(q), let b = r.said(arranged) else { return false }
        return r.words.filter { $0 == arranged }.count == 1 && !b.cut && b.to > 0 && b.from >= a.to && (after == nil || b.from >= r.ended[after!] ?? 0) && r.stopped.isEmpty && r.asked.count == asked
    }
    private static func stops(_ words: String, _ voice: String) -> Case {
        .init(name: "“\(words)” during a task", want: "the task stops at once", bits: [.quiet(1), task, .quiet(4), .says(words, voice), .quiet(3.5)], ok: { $0.cut(words) && $0.asked.count == 1 })
    }
    private static func risky(_ words: String, _ voice: String, _ want: String, _ ok: @escaping ([Bool]) -> Bool) -> Case {
        .init(name: "“\(words)” before something risky", want: want, bits: [.quiet(1), deletes, .quiet(3.5), .says(words, voice), .quiet(3)], ok: { $0.did("delete") && ok($0.answered) })
    }

    /// LordMouse's own voice, from a file. It goes by the clock of the room, and a part of it comes back into the microphone a tenth of a second later.
    @MainActor final class Own: Mouth.Pretend {
        struct Said { let words: String, from: Double; var to = 0.0, cut = false }
        private(set) var said: [Said] = []
        private var samples: [Float] = [], at = 0, text = "", marks: [(at: Int, from: Int, to: Int)] = [], word: @MainActor (Int, Int) -> Void = { _, _ in }, over: @MainActor () -> Void = {}
        private var echo = [Float](repeating: 0, count: 4_800)
        private let loud: Float, sound: (String) async -> [Float], clock: () -> Double
        private(set) var isSpeaking = false
        private var turn = 0
        init(_ loud: Float, _ sound: @escaping (String) async -> [Float], _ clock: @escaping () -> Double) { self.loud = loud; self.sound = sound; self.clock = clock }
        func speak(_ t: String, word: @escaping @MainActor (Int, Int) -> Void, over: @escaping @MainActor () -> Void) {
            stop(); isSpeaking = true; turn += 1; samples = []; at = 0; text = t; self.word = word; self.over = over
            let mine = turn
            said.append(Said(words: t, from: clock()))
            Task {
                let all = await sound(t)
                guard mine == turn, isSpeaking else { return }
                // Where each word is, by its place in the text: near enough.
                let whole = max(1, (t as NSString).length)
                var from = 0
                marks = t.split(separator: " ").map { w in let n = (String(w) as NSString).length; defer { from += n + 1 }; return (all.count * from / whole, from, from + n) }
                samples = all
            }
        }
        func stop() { if isSpeaking { ends(cut: true) } }
        private func ends(cut: Bool) { isSpeaking = false; samples = []; said[said.count - 1].to = clock(); said[said.count - 1].cut = cut }
        /// As much of it as this lasts, and what comes back of it is mixed in.
        func pass(_ b: AVAudioPCMBuffer) {
            let n = Int(b.frameLength), p = b.floatChannelData![0]
            for i in 0..<n {
                echo.append(at < samples.count ? samples[at] : 0)
                if at < samples.count { at += 1 }
                p[i] += echo[i] * loud
            }
            echo.removeFirst(n)
            while let m = marks.first, m.at <= at, isSpeaking, !samples.isEmpty { marks.removeFirst(); word(m.from, m.to) }
            if isSpeaking, !samples.isEmpty, at >= samples.count { ends(cut: false); marks = []; over() }
        }
    }

    /// Holds a conversation, in real time.
    func hold(_ c: Case) async -> Result {
        var r = Result()
        // Made beforehand: that takes a moment, and would hold the conversation up.
        for case .says(let words, let voice) in c.bits { _ = await Self.make(words, voice, dir) }
        // Its own as well: else its question begins a second late the first time, and an answer never falls on the end of it.
        if c.loud != nil { for words in ["Was that for me?", c.result] where !words.isEmpty { _ = await Self.make(words, Self.ownVoice, dir) } }
        let from = Date()
        func now() -> Double { Date().timeIntervalSince(from) }
        final class Count: @unchecked Sendable { private let lock = NSLock(); private var n = 0; func add() { lock.withLock { n += 1 } }; var all: Int { lock.withLock { n } } }
        let calls = Count()
        var stop = {}
        OwnKey.forget(); OwnKey.pretendURL = nil
        if let s = c.service {
            let answer = #"{"text":"\#(s)"}"#
            if s.isEmpty { OwnKey.pretendURL = "http://127.0.0.1:1/" }
            else if let server = try? Live.pretendAnswer("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(answer.utf8.count)\r\nConnection: close\r\n\r\n\(answer)", slow: c.slow, { calls.add() }) {
                stop = server.stop; OwnKey.pretendURL = "http://127.0.0.1:\(server.port)/"
            }
        }
        defer { stop() }
        let own = c.loud.map { loud in
            Own(loud, { [dir, format] t in
                _ = await Self.make(t, Self.ownVoice, dir)
                return (Self.sound(t, Self.ownVoice, dir, format) ?? []).flatMap { b in Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength))) }
            }, now)
        }
        Mouth.pretendVoice = own; Media.pretendPlays = false
        Preferences.pretendSpeaks = c.speaks ? nil : false
        defer { Mouth.pretendVoice = nil; Media.pretendPlays = false; Preferences.pretendSpeaks = nil }
        // The work: a long task, a question before something risky, or done at once.
        Model.pretendWork = { [m] request in
            r.asked.append(request)
            let t = request.lowercased()
            if t.contains("delete") {
                let yes = await m.ask(Engine.Question(action: "Press \("Delete basket")", app: "Shop", frame: .zero))
                r.answered.append(yes)
                return yes ? [.worked("Done")] : [.failed("Cancelled.")]
            }
            if t.contains("week") {
                while !Task.isCancelled {
                    if c.ends?(m) == true { return [.worked(Said(verbatim: c.result))] }
                    try? await Task.sleep(for: .milliseconds(50))
                }
                r.stopped.append(now())
                return [.stopped]
            }
            if c.asksBack { m.waiting = true; return [.answer(Said(verbatim: "Shall I go on?"))] }
            return [.worked("Done")]
        }
        m.close(); m.target = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier ?? 0; m.appName = "Shop"
        m.voice.pretendMicrophone = {}
        // What it shows and does, watched all the time.
        var words = "", question: UUID?
        let watch = Task {
            while !Task.isCancelled {
                if m.paused { r.paused = true } else if r.paused, m.job != nil { r.wentOn = true }
                if let d = m.doubt { r.doubt = true; if d.id != question { question = d.id; r.questions += d.asks ? 1 : 0; r.notes.append(String(format: "%.1f ", now()) + d.note) } }
                for q in m.queued where !r.changes.contains(q) { r.changes.append(q) }
                if m.heard != words { words = m.heard; r.heard.append(String(format: "%5.1f  ", now()) + words) }
                if !m.current.isEmpty, r.notes.last != m.current { r.notes.append(m.current) }
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
        if !c.closed { m.startTalking() }
        // The room: never quite silent, and always at the pace of real sound.
        var fed = 0.0
        var tune = 0
        func feed(_ sound: AVAudioPCMBuffer) async {
            var b = sound
            // Never into the buffers of a sound that is used again.
            if own != nil || Media.pretendPlays == true, let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: b.frameCapacity) {
                copy.frameLength = b.frameLength
                for i in 0..<Int(b.frameLength) {
                    copy.floatChannelData![0][i] = b.floatChannelData![0][i]
                    guard Media.pretendPlays == true else { continue }
                    // Chords that change every half a second.
                    tune += 1
                    let t = Float(tune) / 48_000, root: Float = [220, 262, 196, 247][tune / 24_000 % 4]
                    copy.floatChannelData![0][i] += 0.02 * (sin(2 * .pi * root * t) + sin(2 * .pi * root * 1.25 * t) + sin(2 * .pi * root * 1.5 * t))
                }
                b = copy
            }
            own?.pass(b)
            if m.voice.isOpen { m.voice.feed(b) }
            fed += Double(b.frameLength) / format.sampleRate
            let early = fed - now()
            if early > 0 { try? await Task.sleep(for: .seconds(early)) }
        }
        fed = now()
        for bit in c.bits {
            switch bit {
            case .quiet(let s): for b in room(s) { await feed(b) }
            case .says(let words, let voice):
                guard let sound = Self.sound(words, voice, dir, format) else { r.notes.append("no sound for “\(words)” by \(voice)"); continue }
                r.began[words] = now()
                for b in sound { await feed(b) }
                r.ended[words] = now()
            case .wait(let cue, let most):
                let until = fed + most
                func there() -> Bool {
                    switch cue {
                    case .begins(let w): return own?.said.contains { $0.words == w } == true
                    case .ends(let w): return own?.said.contains { $0.words == w && $0.to > 0 } == true
                    }
                }
                while !there(), fed < until { for b in room(0.05) { await feed(b) } }
            case .later: m.pretendLater()
            case .music(let on): Media.pretendPlays = on
            case .down: m.shortcut(down: true)
            case .up: m.shortcut(down: false)
            }
        }
        r.talking = m.talking; r.working = m.job != nil && !m.stopping; r.sent = calls.all; r.voice = own?.said ?? []
        watch.cancel()
        let counted = r      // what follows is only tidying up
        m.job?.cancel(); m.answer(false); m.endTalking()
        for _ in 0..<60 where m.job != nil || m.talking { try? await Task.sleep(for: .milliseconds(50)) }
        m.close(); await m.voice.cancel()
        try? await Task.sleep(for: .milliseconds(300))
        return counted
    }

    private func room(_ seconds: Double) -> [AVAudioPCMBuffer] {
        (0..<max(1, Int(seconds * format.sampleRate / 1024))).map { _ in
            let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!; b.frameLength = 1024
            for i in 0..<1024 { b.floatChannelData![0][i] = Float.random(in: -0.0008...0.0008) }
            return b
        }
    }
    /// Words spoken by one of macOS' own voices into a file, without a sound, and cut to the size a microphone hands over.
    nonisolated private static func file(_ words: String, _ voice: String, _ dir: String) -> String { dir + "/" + String((voice + " " + words).map { $0.isLetter ? $0 : "-" }.prefix(120)) + ".wav" }
    nonisolated private static func make(_ words: String, _ voice: String, _ dir: String) async -> Bool {
        let file = file(words, voice, dir)
        if FileManager.default.fileExists(atPath: file) { return true }
        return await Task.detached {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/say"); p.arguments = ["-v", voice, "-o", file, "--data-format=LEI16@48000", words]
            guard (try? p.run()) != nil else { return false }
            p.waitUntilExit()
            return p.terminationStatus == 0
        }.value
    }
    private static func sound(_ words: String, _ voice: String, _ dir: String, _ format: AVAudioFormat) -> [AVAudioPCMBuffer]? {
        guard let f = try? AVAudioFile(forReading: URL(fileURLWithPath: file(words, voice, dir))), f.length > 0, f.processingFormat == format else { return nil }
        var out: [AVAudioPCMBuffer] = []
        while f.framePosition < f.length { guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024), (try? f.read(into: b, frameCount: 1024)) != nil, b.frameLength > 0 else { break }; out.append(b) }
        return out
    }
}
#endif
