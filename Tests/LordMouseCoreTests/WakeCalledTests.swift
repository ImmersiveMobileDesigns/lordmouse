import Testing
@testable import LordMouseCore

/// Its name in a conversation. Nothing here reads or changes what the person called it.
@Suite(.serialized) struct WakeCalledTests {
    private let own = "Hey LordMouse"
    private func called(_ said: String, _ phrase: String = "Hey LordMouse", busy: Bool = true) -> String? { Wake.called(said, by: phrase, learnt: [], busy: busy) }
    private func starts(_ s: String, _ p: String = "Hey LordMouse") -> Bool { Wake.starts(s, with: p, also: []) }
    private func rest(_ s: String) -> String { Wake.rest(s, after: own, also: []) }

    @Test func thePhraseAsPeopleSayIt() {
        for said in ["Hey, Lord Mouse, open Safari", "hey lordmouse", "Okay LordMouse turn on dark mode", "Lord Mouse, stop", "Hi, Lord Mouth.", "हे लॉर्ड माउस, नोट्स खोलो", "હે લોર્ડ માઉસ", "ヘイロードマウス、メモ帳を開いて", "OK Load Mouse", "Hey, LoadMouse, open Notes"] { #expect(starts(said) && Wake.compatible(said, with: own), "\(said)") }
        for said in ["hey there how are you", "the lord of the rings", "Hey Lord", "I told the lord mouse to go", "a mouse", "Hey, more mouse pads", "Load mouse settings", "Hey, can you load mouse drivers", ""] { #expect(!starts(said), "\(said)") }
        for (said, left) in [("Hey, Lord Mouse, open Safari.", "open Safari"), ("Hey LordMouse open Safari", "open Safari"), ("Hey Lord Mouse", ""), ("Hey LordMouse.", ""), ("Lord Mouse, search for “red shoes”", "search for “red shoes"),
            ("हे लॉर्ड माउस, नोट्स खोलो", "नोट्स खोलो"), ("ヘイロードマウス、メモ帳を開いて", "メモ帳を開いて"), ("Hey LordMouse, it's 5 o'clock: open Notes", "it's 5 o'clock: open Notes")] { #expect(rest(said) == left, "\(said)") }
    }

    @Test func nearlyTheNameIsEnoughToHoldItBack() {
        for (said, left) in [("Load mouse, stop.", "stop"), ("LoadMouse stop", "stop"), ("Load mouse. Wait!", "Wait"), ("Lot mouse, no", "no"), ("load mouse cancel that", "cancel that"), ("Load mouse, रुको।", "रुको")] { #expect(starts(said) && rest(said) == left, "\(said)") }
        // Nothing else may follow it, above all no yes, and a name of the person's own has no such spellings.
        for said in ["Load mouse", "Load mouse, yes", "Load mouse, go ahead", "Load mouse, open Notes", "Load mouse settings", "Load mouse stop button settings", "Load mousestop", "Please load mouse, stop"] { #expect(!starts(said), "\(said)") }
        for name in ["Hey Luna", "Hey Captain LordMouse"] { #expect(!starts("Load mouse, stop", name), "\(name)") }
        #expect(Wake.afterNearly("Load Mouse.") == "" && Wake.afterNearly("load mouse mats") == "mats" && Wake.afterNearly("mouse") == nil)
        // It isn't let go of halfway.
        for said in ["Load", "Load mouse", "OK, load mou", "Load mouse, st"] { #expect(Wake.compatible(said, with: own), "\(said)") }
        for said in ["Load the washing machine", "more mouse"] { #expect(!Wake.compatible(said, with: own), "\(said)") }
    }

    @Test func inAConversationItsNameCountsFirstOrLast() {
        for (said, left) in [("Hey LordMouse, stop.", "stop"), ("LordMouse, stop", "stop"), ("Lord Mouse stop it now", "stop it now"), ("stop LordMouse", "stop"), ("Stop, Lord Mouse!", "Stop"), ("Open YouTube, LordMouse.", "Open YouTube"),
            ("LordMouse open YouTube", "open YouTube"), ("Hey LordMouse", ""), ("LordMouse?", ""), ("LordMouse what time is it", "what time is it"), ("Yes, LordMouse", "Yes"), ("LordMouse yes", "yes"), ("that's all LordMouse", "that's all"),
            ("Stop, load mouse.", "Stop"), ("Load mouse, stop", "stop"), ("LordMouse, the blue one", "the blue one"), ("No LordMouse", "No"), ("LordMouse stop …", "stop"), ("stop LordMouse …", "stop"),
            ("Load mouse.", ""), ("Loadmouse", ""), ("Load mouse, please.", ""), ("Please, load mouse", ""), ("LordMouse, please", ""), ("please, LordMouse!", ""), ("Hey LordMouse, please", ""), ("LordMouse. Seriously!", ""), ("LordMouse, now!", "")] { #expect(called(said) == left, "\(said)") }
        // Talked about, not to.
        for said in ["LordMouse is really good", "What is LordMouse?", "open LordMouse", "LordMouse settings", "I told him about LordMouse", "Load mouse, open Notes", "Load mouse settings", "yes, load mouse", "stop the mouse", "the mouse", "open YouTube", ""] { #expect(called(said) == nil, "\(said)") }
        // In the middle of what others say, or a video, only a stop counts.
        for said in ["and then he went to the store hey lord mouse stop and bought some milk", "He told me yesterday. Hey, LordMouse, stop! And then we went home.", "It rained, LordMouse, stop it now, and we left", "so I said yes load mouse stop and he left", "Good evening. LordMouse stop."] { #expect(called(said) == "stop", "\(said)") }
        #expect(called("and then he left, Luna, stop, it was late", "Hey Luna") == "stop")
        // With nothing to stop they don't, and what to stop is a request.
        for said in ["and then he went to the store hey lord mouse stop and bought some milk", "Um, LordMouse, stop Spotify"] { #expect(called(said, busy: false) == nil, "\(said)") }
        #expect(called("Um, LordMouse, stop Spotify") == nil)
        for said in ["I told LordMouse to stop when it rains", "He said LordMouse is great, and yes", "So open LordMouse and click", "We went out, hey LordMouse, open Notes, and came back", "Then LordMouse stops the song", "it says yes, LordMouse, yes, and goes on", "I like LordMouse stop the music and go"] { #expect(called(said) == nil, "\(said)") }
        // A name of the person's own, and its real one beside it.
        for (said, left) in [("Hey Luna, stop", "stop"), ("Luna, stop.", "stop"), ("Luna stop", "stop"), ("stop Luna", "stop"), ("Luna, open YouTube", "open YouTube"), ("Hey Luna, the blue one", "the blue one"), ("Luna", ""), ("LordMouse, stop", "stop"), ("Hey LordMouse, open YouTube", "open YouTube")] { #expect(called(said, "Hey Luna") == left, "\(said)") }
        for said in ["Luna ate my lunch", "Luna, dinner is ready", "I love Luna", "Luna, yes", "yes, Luna", "lunatic"] { #expect(called(said, "Hey Luna") == nil, "\(said)") }
        #expect(called("ルナ、やめて", "Hey ルナ") == "やめて" && called("हे लॉर्ड माउस, रुको") == "रुको")
    }

    @Test func itsNameAndAStopCountAcrossABreath() {
        func told(_ before: String, _ now: String, _ breath: Bool = true, _ phrase: String = "Hey LordMouse") -> Bool { Wake.stopsByName(before, now, breath: breath, phrase, []) }
        for (before, now) in [("", "Hey LordMouse, stop."), ("Hey LordMouse", "stop"), ("and then he went home, hey Lord Mouse", "Stop it."), ("and then he went home", "hey LordMouse, stop"), ("and then he", "went home, load mouse, stop"), ("He went home. Stop", "LordMouse."), ("", "Stop, LordMouse!"),
            ("Hey LordMouse, stop", "stop."), ("कल मिलते हैं", "हे लॉर्ड माउस रुको"), ("Hey LordMouse.", "Please stop now")] { #expect(told(before, now), "\(before) | \(now)") }
        // What is said to it may have the word in it, and what is said about it too.
        for (before, now) in [("Hey LordMouse, write to Anna", "stop."), ("Hey LordMouse", "stop Spotify"), ("", "LordMouse, stop the music"), ("I told LordMouse to", "stop."), ("He went home.", "Stop."), ("He went home.", "LordMouse."), ("", "Hey LordMouse, open Notes"), ("", "")] { #expect(!told(before, now), "\(before) | \(now)") }
        // Its last word may go on: "stop | the music".
        for (now, yes) in [("Hey LordMouse, stop.", false), ("Hey LordMouse, stop it", false), ("Hey LordMouse, stop and he left", true), ("Hey LordMouse, stop. And then", true)] { #expect(told("", now, false) == yes, "\(now)") }
        #expect(told("and then he left", "Luna, stop", true, "Hey Luna") && !told("I love Luna", "and then he left", true, "Hey Luna"))
    }

    @Test func itCanBeToldToCloseItself() {
        for said in ["Close LordMouse", "close, LordMouse.", "Quit Lord Mouse", "Can you close LordMouse please?", "Turn yourself off.", "turn off LordMouse", "Turn LordMouse off", "shut down LordMouse", "Hide the LordMouse panel", "please hide yourself"] { #expect(Wake.closesIt(said, own), "\(said)") }
        for said in ["Close Luna", "turn Luna off", "close LordMouse"] { #expect(Wake.closesIt(said, "Hey Luna"), "\(said)") }
        for said in ["close", "close the window", "LordMouse, close the window", "Hey LordMouse, close", "close the panel", "close LordMouse settings", "open LordMouse", "turn off the light", "Close Luna", "turn off", "hide the panel"] { #expect(!Wake.closesIt(said, own), "\(said)") }
    }
}
