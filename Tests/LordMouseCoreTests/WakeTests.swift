import AVFoundation
import Foundation
import Speech
import Testing
@testable import LordMouseCore

/// Stands in for the microphone: nothing is ever listened to.
private final class PretendMicrophone: @unchecked Sendable {
    struct None: Error {}
    private let lock = NSLock()
    private var _there = true, _on = false, _opened = 0, _taps = 0, _most = 0
    private func locked<T>(_ f: () throws -> T) rethrows -> T { lock.lock(); defer { lock.unlock() }; return try f() }
    var there: Bool { get { locked { _there } } set { locked { _there = newValue } } }
    var on: Bool { locked { _on } }
    var opened: Int { locked { _opened } }
    /// Two taps at once end the whole app.
    var mostTaps: Int { locked { _most } }
    /// What macOS does when the microphone changes: the engine stops, and its tap stays.
    func unplug(another: Bool) { locked { _on = false; _there = another } }

    var asMicrophone: Wake.Microphone {
        .init(open: { _ in try self.locked { guard self._there else { throw None() }; self._opened += 1; self._taps += 1; self._most = max(self._most, self._taps); self._on = true } },
              close: { self.locked { self._taps = 0; self._on = false } }, isOn: { self.on })
    }
}
private func soon(_ done: () -> Bool) async -> Bool { for _ in 0..<200 { if done() { return true }; try? await Task.sleep(for: .milliseconds(10)) }; return done() }

@Test func theWakePhraseGoesOnWithAnotherMicrophone() async throws {
    let m = PretendMicrophone(), wake = Wake(microphone: m.asMicrophone, wait: 0.02)
    try wake.start()
    #expect(m.on && m.opened == 1)
    m.unplug(another: true); wake.sayMicrophoneChanged()
    #expect(await soon { m.on } && m.opened == 2 && m.mostTaps == 1)
    // Something else about the sound changed, and it still hears: nothing to do.
    wake.sayMicrophoneChanged(); try? await Task.sleep(for: .milliseconds(60))
    #expect(m.opened == 2)
    wake.stop(); #expect(!m.on)
}

@Test func theWakePhraseWaitsForAMicrophone() async throws {
    let m = PretendMicrophone(), wake = Wake(microphone: m.asMicrophone, wait: 0.02)
    try wake.start()
    m.unplug(another: false); wake.sayMicrophoneChanged()
    try? await Task.sleep(for: .milliseconds(100))
    #expect(!m.on && m.opened == 1)
    m.there = true
    #expect(await soon { m.on } && m.opened == 2 && m.mostTaps == 1)
    wake.stop(); #expect(!m.on)
}

/// LordMouse opens before the headphones are connected: the phrase the person had turned on waits for them.
@Test func startedWithoutAMicrophoneItWaitsIfAsked() async throws {
    let m = PretendMicrophone(), wake = Wake(microphone: m.asMicrophone, wait: 0.02)
    m.there = false
    try wake.start(waits: true)
    try? await Task.sleep(for: .milliseconds(60))
    #expect(!m.on && m.opened == 0)
    m.there = true
    #expect(await soon { m.on } && m.opened == 1)
    try wake.start(waits: true); #expect(m.opened == 1)
    wake.stop(); #expect(!m.on)
    // Turned off while it waits, it stays off.
    m.there = false; try wake.start(waits: true); wake.stop(); m.there = true
    try? await Task.sleep(for: .milliseconds(80))
    #expect(!m.on && m.opened == 1)
}

/// Turned off means off: no microphone that comes back later turns it on again.
@Test func turnedOffItNeverListensAgain() async throws {
    let m = PretendMicrophone(), wake = Wake(microphone: m.asMicrophone, wait: 0.02)
    try wake.start()
    m.unplug(another: false); wake.sayMicrophoneChanged()
    try? await Task.sleep(for: .milliseconds(60))
    wake.stop(); m.there = true; wake.sayMicrophoneChanged()
    try? await Task.sleep(for: .milliseconds(120))
    #expect(!m.on && m.opened == 1)
    // Never turned on, it doesn't start either. With no microphone, starting says so and leaves nothing waiting.
    let other = PretendMicrophone(), idle = Wake(microphone: other.asMicrophone, wait: 0.02)
    idle.sayMicrophoneChanged(); other.there = false
    #expect(throws: PretendMicrophone.None.self) { try idle.start() }
    other.there = true; try? await Task.sleep(for: .milliseconds(80))
    #expect(!other.on && other.opened == 0)
}

/// Where macOS says this Mac can't run the new recogniser, as Apple's isAvailable does by its hardware, the older one takes over everywhere.
/// Before, LordMouse only asked which macOS it was, and then found no language at all. Only looks: asks nothing and listens to nothing.
@Test func theOlderRecogniserTakesOverWhereTheNewOneCantRun() async {
    let known = Set(SFSpeechRecognizer.supportedLocales().map { $0.identifier(.bcp47) })
    await Voice.$supported.withValue(false) {
        #expect(Voice.older)
        #expect(Set(await Voice.languages().map(\.0)) == known)
        let language = await Voice.locale(), files = await Voice.files()
        if !known.isEmpty { #expect(language != nil && files != .canGet) }      // these files come with Dictation: there is nothing to fetch
    }
    guard #available(macOS 26, *) else { #expect(Voice.older); return }
    await Voice.$supported.withValue(true) { #expect(!Voice.older) }
    if ProcessInfo.processInfo.environment["LORDMOUSE_OLDSPEECH"] == nil { #expect(Voice.older == !SpeechTranscriber.isAvailable) }
}

/// A name of the person's own. These share what is saved, so they run one after the other.
@Suite(.serialized) struct NameTests {
    private func kept(_ body: () -> Void) {
        let d = UserDefaults.standard, phrase = d.string(forKey: "wake.phrase"), heard = d.stringArray(forKey: "wake.heard")
        defer { d.set(phrase, forKey: "wake.phrase"); d.set(heard, forKey: "wake.heard") }
        d.removeObject(forKey: "wake.phrase"); d.removeObject(forKey: "wake.heard")
        body()
    }

    @Test func aNameGetsHeyInFront() {
        kept {
            #expect(Wake.phrase == "Hey LordMouse" && Wake.name == "LordMouse")
            for (typed, phrase, name) in [("Luna", "Hey Luna", "Luna"), ("  hey   Luna ", "Hey Luna", "Luna"), ("Mr. Whiskers", "Hey Mr. Whiskers", "Mr. Whiskers"), ("ルナ", "Hey ルナ", "ルナ"),
                                          ("", "Hey LordMouse", "LordMouse"), ("  ", "Hey LordMouse", "LordMouse"), ("!!", "Hey LordMouse", "LordMouse"), ("lord mouse", "Hey LordMouse", "LordMouse"), ("Hey", "Hey Hey", "Hey")] {
                Wake.name = typed
                #expect(Wake.phrase == phrase && Wake.name == name, "\(typed)")
            }
            Wake.name = String(repeating: "a", count: 300); #expect(Wake.name.count == 30)
            // One set in Settings may have no greeting. It stays as it is.
            Wake.phrase = "Computer"; #expect(Wake.name == "Computer" && Wake.starts("Computer, next slide", with: Wake.phrase))
        }
    }

    @Test func aNameNeedsItsGreeting() {
        kept {
            for said in ["Hey Luna", "Okay Luna, open Notes", "Hi, Luna!"] { #expect(Wake.starts(said, with: "Hey Luna"), "\(said)") }
            for said in ["Luna, come here", "A luna moth", "Hey Lunatic", "Hey there", "I said hey Luna"] { #expect(!Wake.starts(said, with: "Hey Luna"), "\(said)") }
            #expect(Wake.rest("Hey Luna, open Notes.", after: "Hey Luna") == "open Notes")
        }
    }

    /// No spaces between the words, "hey" in their own letters, and either kana.
    @Test func namesInJapaneseKoreanAndChinese() {
        kept {
            for (said, phrase, rest) in [("ヘイルナ、Safariを開いて", "Hey ルナ", "Safariを開いて"), ("ヘイ るな メモを開いて", "Hey ルナ", "メモを開いて"), ("헤이 루나, 메모 열어 줘", "Hey 루나", "메모 열어 줘"), ("헤이루나 메모 열어 줘", "Hey 루나", "메모 열어 줘"), ("嘿，小月，打开备忘录", "Hey 小月", "打开备忘录")] {
                #expect(Wake.starts(said, with: phrase) && Wake.compatible(said, with: phrase), "\(said)")
                #expect(Wake.rest(said, after: phrase) == rest, "\(said): \(Wake.rest(said, after: phrase))")
            }
            #expect(Wake.compatible("ヘイ", with: "Hey ルナ") && !Wake.compatible("ヘイ田中さん", with: "Hey ルナ") && !Wake.starts("ルナが来た", with: "Hey ルナ"))
            #expect(Wake.starts("हे लूना, नोट्स खोलो", with: "Hey लूना") && Wake.rest("हे लूना, नोट्स खोलो", after: "Hey लूना") == "नोट्स खोलो")
        }
    }

    /// Some names are never written the way the person spells them. A yes in Setup makes what was heard count too, until the name changes.
    @Test func whatWasHeardCanStandForTheName() {
        kept {
            Wake.name = "Saoirse"
            #expect(!Wake.starts("Hey, Seersha, open Notes", with: Wake.phrase))
            Wake.learn("Hey, Seersha.")
            #expect(Wake.starts("Hey, Seersha, open Notes", with: Wake.phrase) && Wake.compatible("Hey Seer", with: Wake.phrase) && Wake.rest("Hey, Seersha, open Notes", after: Wake.phrase) == "open Notes")
            #expect(Wake.starts("Hey Saoirse", with: Wake.phrase))
            Wake.learn("hey seersha"); #expect(Wake.learnt == ["hey seersha"])
            Wake.name = "Saoirse"; #expect(!Wake.learnt.isEmpty)
            Wake.name = "Luna"; #expect(Wake.learnt.isEmpty && !Wake.starts("Hey Seersha", with: Wake.phrase))
            // Nothing that is said all the time, and no whole sentence.
            for no in ["", "Hey", "Okay.", "the", "um", "a b", "I think we should have lunch at one", "はい", "그래"] { #expect(!Wake.canLearn(no), "\(no)"); Wake.learn(no) }
            #expect(Wake.learnt.isEmpty)
            #expect(Wake.canLearn("ヘイロードマウス")); Wake.learn("ヘイロードマウス")
            #expect(Wake.starts("ヘイロードマウス、Safariを開いて", with: Wake.phrase) && Wake.rest("ヘイロードマウス、Safariを開いて", after: Wake.phrase) == "Safariを開いて")
        }
    }
}
