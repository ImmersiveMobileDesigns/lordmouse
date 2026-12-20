import Foundation
import Testing
@testable import LordMouseCore

struct MediaTests {
    @Test func requestsAboutWhatIsPlayingAreKnownInSeveralLanguages() {
        for s in ["Pause the song.", "pause the music", "Stop this video", "Post the music.", "गाना बंद करो", "गाना रोक दो", "Pausiere die Musik", "arrête la musique", "pausa la canción", "ferma la musica", "zet de muziek stop", "pare a música", "音楽を止めて", "음악 멈춰", "暂停音乐"] { #expect(Media.asked(s) == .pause, "\(s)") }
        for s in ["next song", "Skip this song", "अगला गाना", "अगला गाना लगाओ", "go to the next video", "nächstes Lied", "下一首歌"] { #expect(Media.asked(s) == .next, "\(s)") }
        #expect(Media.asked("previous song") == .previous)
        #expect(Media.asked("resume the music") == .play)
        #expect(Media.asked("गाना चालू करो") == .play)
        // Anything more than that is for the AI.
        for s in ["play some music", "post the video", "stop the music when the timer ends", "open youtube and play song", "close the window", "pause", "next", "stop", "undo", "close", ""] { #expect(Media.asked(s) == nil, "\(s)") }
        // On its own only in a conversation, when something is known to be playing.
        #expect(Media.asked("Pause.", alone: true) == .pause)
        #expect(Media.asked("pause it", alone: true) == .pause)
        for s in ["close", "it", "post", "pause the song and the video next to it"] { #expect(Media.asked(s, alone: true) == nil, "\(s)") }
    }
    @Test func whatALoneWordStandsForIsUnderstood() {
        for a in [Media.Ask.pause, .play, .next, .previous] { #expect(Media.asked(a.words) == a) }
    }
    @Test func aKeyIsPressedOnlyWhenItCanBeAboutSomething() {
        #expect(!Media.can(.pause, playing: false, paused: true) && Media.can(.pause, playing: true, paused: false))
        // The same key would pause what is playing, or start something nobody asked for.
        #expect(!Media.can(.play, playing: true, paused: true) && !Media.can(.play, playing: false, paused: false) && Media.can(.play, playing: false, paused: true))
        #expect(!Media.can(.next, playing: false, paused: false) && Media.can(.next, playing: true, paused: false) && Media.can(.previous, playing: false, paused: true))
    }
    @Test func callsAndMacOSItselfAreNotMusic() {
        #expect(Media.counts(.init(pid: 9999, app: "com.spotify.client", listens: false)))
        #expect(Media.counts(.init(pid: 9999, app: "com.google.Chrome.helper", listens: false)))
        #expect(!Media.counts(.init(pid: 9999, app: "com.microsoft.teams2", listens: true)))
        #expect(!Media.counts(.init(pid: 9999, app: "com.apple.controlcenter", listens: false)))
        #expect(!Media.counts(.init(pid: getpid(), app: "app.lordmouse.mac", listens: false)))
    }
}

struct PatienceTests {
    @Test func aConversationThatMakesNoSenseEndsByItself() {
        var p = Talk.Patience()
        #expect(p.after(gotSomewhere: false, unclear: true, stopped: false, overSound: false) == .goOn)
        #expect(p.after(gotSomewhere: false, unclear: true, stopped: false, overSound: false) == .noSense)
        // Something that worked in between starts the count again.
        _ = p.after(gotSomewhere: false, unclear: true, stopped: false, overSound: false)
        #expect(p.after(gotSomewhere: true, unclear: false, stopped: false, overSound: false) == .goOn)
        #expect(p.after(gotSomewhere: false, unclear: true, stopped: false, overSound: false) == .goOn)
    }
    @Test func threeMissesEndItAndAStopOrASongDoesNot() {
        var p = Talk.Patience()
        for v in [Talk.Patience.Verdict.goOn, .goOn] { #expect(p.after(gotSomewhere: false, unclear: false, stopped: false, overSound: false) == v) }
        #expect(p.after(gotSomewhere: false, unclear: false, stopped: true, overSound: false) == .goOn)
        for _ in 0..<5 { #expect(p.after(gotSomewhere: false, unclear: true, stopped: false, overSound: true) == .goOn) }
        #expect(p.after(gotSomewhere: false, unclear: false, stopped: false, overSound: false) == .notHeard)
    }
    @Test func anUnsureYesApprovesNothingAndSongWordsAreLeftOut() {
        #expect(Talk.unsureYes("Yes.", sure: 0.4) && !Talk.unsureYes("Yes.", sure: 0.87))
        #expect(!Talk.unsureYes("no", sure: 0.4))              // a no never needs to be sure
        #expect(!Talk.unsureYes("yes", sure: 0))               // an older recogniser that doesn't say
        #expect(Talk.fromSound("dancing in the light", sure: 0.4) && !Talk.fromSound("open calculator then press six", sure: 0.68))
        #expect(!Talk.fromSound("stop", sure: 0.2))
    }
    @Test func theVoiceFitsTheLetters() {
        #expect(Mouth.written("The total is 42") == nil)
        #expect(Mouth.written("गाना रोक दिया") == ["hi", "mr"])
        #expect(Mouth.written("計算機を開きました") == ["ja"])
        #expect(Mouth.written("已打开计算器")?.first == "zh")
        #expect(Mouth.written("I pressed “गाना”, as you asked me to") == nil)
    }
}

struct TongueTests {
    private func means(_ mode: Talk.Mode, _ said: String, own: Bool = false, speaking: String = "") -> Talk.Intent { Talk.route(mode, said, speaking: speaking, own: own, sure: 0.9) }

    @Test func stopYesAndNoAreKnownInEveryLanguageItListensFor() {
        for t in Tongue.all {
            Words.$ownCodes.withValue([t.code + "-XX"]) {
                for w in t.stop { #expect(means(.working, w) == .stop && means(.asking, w) == .no && Talk.halts(w), "\(t.code) \(w)") }
                for w in t.pause { #expect(means(.working, w) == .pause, "\(t.code) \(w)") }
                for w in t.resume { #expect(means(.working, w) == .resume, "\(t.code) \(w)") }
                for w in t.yes { #expect(means(.asking, w) == .yes && means(.asking, w, own: true) == .ignore, "\(t.code) \(w)") }
                for w in t.no { #expect(means(.asking, w) == .no, "\(t.code) \(w)") }
                for w in t.end { #expect(means(.idle, w) == .end, "\(t.code) \(w)") }
            }
        }
    }
    @Test func aYesInALanguageNobodyHereSpeaksApprovesNothing() {
        Words.$ownCodes.withValue(["en-US"]) { for t in Tongue.all { for w in t.yes where Talk.key(w) != "" { #expect(means(.asking, w) != .yes, "\(t.code) \(w)") } } }
    }
    @Test func stopGetsThroughWhileItTalksInThoseLanguagesToo() {
        Words.$ownCodes.withValue(["ru-RU"]) {
            #expect(Talk.halts("открываю калькулятор стоп", over: "Открываю калькулятор"))
            #expect(!Talk.halts("нажимаю стоп", over: "Нажимаю стоп"))
        }
        #expect(Tongue.of(["no-NO"]).map(\.code) == ["nb"])
    }
}
