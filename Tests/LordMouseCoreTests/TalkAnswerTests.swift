import Testing
@testable import LordMouseCore

private typealias I = Talk.Intent
private func route(_ m: Talk.Mode, _ s: String, _ speaking: String = "", own: Bool = false, _ question: String? = nil) -> I { Talk.route(m, s, speaking: speaking, own: own, sure: 1, question: question) }
private func isRequest(_ i: I) -> Bool { if case .request = i { return true }; return false }
private func isSteer(_ i: I) -> Bool { if case .steer = i { return true }; return false }

/// Waiting, going on, and what counts as a yes or a no.
@Suite(.serialized) struct TalkAnswerTests {
    @Test func aWaitIsHeardInMoreWords() {
        for said in ["give me a second", "give me a minute please", "just a minute", "a second", "hold on a minute", "hang on for a moment", "wait for me", "wait until I'm back", "hold on while I check something", "hold it", "hold up", "wait there", "not so fast", "wait a bit", "wait five minutes", "one more minute", "another minute", "not now please", "no, not now, man", "okay wait"] {
            #expect(Talk.order(said) == .pause && route(.working, said) == .pause && route(.idle, said) == .ignore && route(.speaking, said, "The weather is fine") == .quiet, "\(said)")
            #expect(Talk.asksNothing(said) && Talk.holdsBack(said), "\(said)")
        }
        for said in ["pause it", "pause this", "pause the task", "pause everything"] { #expect(Talk.order(said) == .pause && route(.working, said) == .pause && isRequest(route(.idle, said)), "\(said)") }
        for said in ["wait until the page has loaded", "wait for my sister and then call her", "a bit", "five minutes", "a while", "pause the video", "hold the shift key", "give me a list"] { #expect(isSteer(route(.working, said)), "\(said)") }
        for said in ["wait", "hold on", "okay wait", "pause it", "ठहरो", "attends"] { #expect(Talk.plainlyWaits(said), "\(said)") }
        for said in ["give me a second", "wait for me", "not yet", "stop", "carry on"] { #expect(!Talk.plainlyWaits(said), "\(said)") }
        for said in ["you can go on", "you can carry on", "okay, go on then", "continue the task", "carry on with it", "proceed", "go on with what you were doing", "continue please", "Yes, carry on", "Yes, continue", "All right, continue", "Continue where you left off", "carry on from there", "sure, go on"] {
            #expect(Talk.order(said) == .resume && route(.working, said) == .resume, "\(said)")
        }
        for said in ["continue with the second one", "go on YouTube", "resume the video", "continue reading the article"] { #expect(isSteer(route(.working, said)), "\(said)") }
        for said in ["I'm finished", "we're finished", "I'm all done", "that's all I need", "all done", "Okay, that's all", "okay, bye"] { #expect(route(.idle, said) == .end, "\(said)") }
        #expect(route(.speaking, "wait", "The weather is fine") == .quiet && route(.speaking, "no", "The weather is fine") == .ignore)
    }

    @Test func whatBeginsWithAWaitIsOneUnlessItSaysWhatToDo() {
        for said in ["Wait, what are you doing?", "Wait, let me do it", "Hold on, let me check", "Actually, wait", "Hang on, I need to save this first", "wait wait, what's that?", "Wait. Why is it doing that?", "wait what are you doing", "hold on let me check", "Wait, why is it doing that?", "wait why did you do that", "Hold on, what happened?", "Wait, what's going on here?", "Wait, he's calling me", "Wait, that's my password", "wait a second, I forgot something", "Hold on. Someone is at the door.",
            "wait 5 minutes", "give me thirty seconds", "wait a little", "I need a minute", "we need a minute", "hold off", "pause for now", "pause for now please", "hold off for now"] {
            #expect(route(.working, said) == .pause && Talk.order(said) == .pause, "\(said)")
            #expect(!Talk.isTalk(said) || Talk.waits(Talk.key(said)), "\(said)")
        }
        for said in ["Wait, use the blue one", "Wait, not that one", "wait, the blue one", "Hold on, make it bigger first", "Wait, I want the blue one", "wait for the page to load, then click Next", "Wait, what about the blue one?", "Wait, what's the weather in Oslo?", "wait until the page has loaded", "let me do it", "what are you doing"] { #expect(isSteer(route(.working, said)), "\(said)") }
        // What comes after the wait says more than that.
        for said in ["Wait, stop!", "wait, cancel that", "Hold on, forget it", "wait wait, never mind", "Wait a second, stop", "No wait, cancel", "Wait, no!", "hold on, no no", "Wait, don't"] { #expect(route(.working, said) == .stop && Talk.order(said) == .stop && route(.asking, said) == .no, "\(said)") }
        for said in ["Wait, don't send it", "Hold on, not that one", "wait, don't"] { #expect(route(.asking, said) == .no, "\(said)") }
        for said in ["Wait, don't use that one", "wait, no, the other one", "Hold on. Don't press that."] { #expect(Talk.refuses(said) && isSteer(route(.working, said)), "\(said)") }
        for said in ["wait for it", "wait until I say so", "Wait, no problem", "hold on to that", "hang on a second", "wait"] { #expect(!Talk.callsOff(said) && !Talk.isNo(said), "\(said)") }
        for (said, asks) in [("What are you doing?", true), ("why is it doing that", true), ("What's going on here?", true), ("what did you just do", true), ("what happened", true), ("what are you doing on Friday", false), ("what's happening in Oslo tonight", false), ("open Calculator", false)] { #expect(Talk.wonders(said) == asks, "\(said)") }
        for said in ["Wait, no!", "wait no", "Wait, not that one", "Hold on. Not that one.", "No, wait, not that", "Wait a minute, use the blue one"] { #expect(Talk.beginsWithAWait(said), "\(said)") }
        for said in ["wait", "wait for him at the station", "wait until the page has loaded", "no", "stop", "open Notes, wait a minute", ""] { #expect(!Talk.beginsWithAWait(said), "\(said)") }
        // Heard into its own voice only the plain ones hold it back.
        #expect(route(.working, "wait, what are you doing", own: true) == .ignore)
        for (said, plain) in [("that's all", true), ("No, that's all, thanks", true), ("Goodbye", true), ("stop listening", true), ("that's all I need", true), ("end the conversation", true), ("bye", false), ("okay, bye", false), ("I'm done", false), ("we're all done", false), ("that's it", false), ("all done", false), ("stop", false)] { #expect(Talk.endsPlainly(said) == plain, "\(said)") }
        for (said, screen) in [("don't use that one", true), ("Don't touch it", true), ("no, don't open that", true), ("don't include the date", true), ("don't tell Rosa", false), ("don't say that", false), ("don't tell her that", false), ("don't cry", false), ("don't eat that", false)] { #expect(Talk.tellsNotTo(said) && Talk.notToDo(said) == screen, "\(said)") }
        #expect(!Talk.tellsNotTo("no, I don't") && !Talk.tellsNotTo("I don't use that"))
        #expect(Talk.endsListening("stop listening") && Talk.endsListening("end the conversation") && !Talk.endsListening("bye") && !Talk.endsListening("that's it"))
    }

    @Test func aNoInMoreWordsIsANo() {
        for (said, all) in [("No, don't send it", false), ("Don't send it", false), ("No, not that one", false), ("not that one", false), ("I said no", false), ("No way!", false), ("Absolutely not.", false), ("I don't want that", false), ("No, use the blue one", false), ("cancel that", false),
            ("Cancel the task", true), ("Cancel everything", true), ("go away", true), ("shut up", true), ("Wait, stop", true), ("Stop, don't send it", true), ("Yes, but don't send it", false), ("No, not that one, the other one", false), ("Not that one, the other one.", false)] { #expect(route(.asking, said) == .no && Talk.stopsAll(said) == all, "\(said)") }
        for said in ["I don't think so", "no need", "Skip it.", "not today", "negative", "maybe later", "nah"] { #expect(route(.asking, said) == .no, "\(said)") }
        for said in ["no", "nope", "stop", "wait stop", "cancel that", "not yet", "नहीं"] { #expect(Talk.plainlyNo(said), "\(said)") }
        for said in ["No, I don't", "not that one", "I said no", "No, the other one"] { #expect(!Talk.plainlyNo(said) && route(.asking, said) == .no, "\(said)") }
        #expect(route(.asking, "not the old ones, but go on") != .no)
        // What only begins with a yes approves nothing, and LordMouse says that it wasn't sure.
        for said in ["yeah go ahead", "Yes, the first one", "okay, but tomorrow", "yes, exactly", "sure, why not", "Yeah, yeah, okay", "yes, but not that one"] { #expect(route(.asking, said) != .yes, "\(said)") }
        for said in ["yeah go ahead", "Yes, the first one", "okay, but tomorrow", "yes, exactly", "sure, why not", "Yeah, yeah, okay"] { #expect(route(.asking, said) == .ignore && Talk.nearlyYes(said) && !Talk.isTalk(said), "\(said)") }
        for said in ["Yes.", "go ahead", "no", "Yes, but don't send it"] { #expect(!Talk.nearlyYes(said), "\(said)") }
        for said in ["Coffee?", "Are you ready?", "he told me yesterday", "the blue one", "open the window"] { #expect(Talk.isTalk(said) && route(.asking, said) == .ignore, "\(said)") }
        for said in ["um", "wait", "hold on", "give me a second", "yes", "no", "stop", "yeah, the first one", ""] { #expect(!Talk.isTalk(said), "\(said)") }
    }

    @Test func aYesIsToldFromWhatPeopleSayAllDay() {
        Words.$ownCodes.withValue(["hi", "es", "tr", "ja", "ko", "zh", "de"]) {
            for said in ["yeah", "yep", "Okay.", "sure", "go ahead", "do it", "ठीक है", "vale", "tamam", "オーケー", "좋아요", "好的", "in Ordnung"] { #expect(Talk.saysYes(said) && Talk.looseYes(said), "\(said)") }
            for said in ["yes", "Yes, please.", "yes do it", "confirm", "हाँ", "हाँ ठीक है", "sí", "sí, claro", "evet", "はい", "네", "是的", "ja klar"] { #expect(Talk.saysYes(said) && !Talk.looseYes(said), "\(said)") }
        }
        // Every language has at least one that is plain.
        for w in Words.all { #expect(w.yes.contains { !Talk.looseYes($0) }, "\(w.code)") }
        for t in Tongue.all { #expect(t.yes.contains { !Talk.looseYes($0) }, "\(t.code)") }
        for said in ["Yeah, I know", "Yeah, he told me", "okay, are you coming?", "yes I told him yesterday", "Sure, see you tomorrow"] { #expect(Talk.yesToSomebody(said) && Talk.isTalk(said) && route(.asking, said) == .ignore, "\(said)") }
        for said in ["yes, the first one", "yes, exactly", "okay, but tomorrow", "yes", "okay", "sure, why not", "he told me", "please do"] { #expect(!Talk.yesToSomebody(said), "\(said)") }
        #expect(Talk.nearlyYes("please do") && !Talk.saysYes("please do"))
        for (said, asked) in [("send it", "Send the message to Anna"), ("Send it, please.", "Send the message"), ("yes, send it", "Send the message to Anna"), ("yes send", "Send the message"), ("delete it", "Press “Delete basket”"), ("okay, buy them all", "Buy 3 tickets"), ("yes, cancel it", "Press Cancel subscription"), ("yes, stop it", "Press Stop sharing")] { #expect(Talk.doesIt(said, asked: asked), "\(said)") }
        // Only by the word for what it would do. A name in the question is no answer to it.
        for (said, asked) in [("yes, Rosa", "Send the message to Rosa"), ("yes, Notes?", "Press Close Notes"), ("press it", "Click Send"), ("send", "Send the message"), ("send it to Rosa", "Send the message to Anna"), ("open it", "Send the message"), ("the message", "Send the message"), ("don't send it", "Send the message"), ("yes", "Send the message"), ("it", "Send it"), ("yes, he did", "Send the message")] { #expect(!Talk.doesIt(said, asked: asked), "\(said)") }
        // What calls something off is no yes, whatever the question is made of.
        for said in ["forget it", "Forget that.", "cancel it", "cancel that", "cancel this", "stop it", "Stop that!", "stop this", "quit it", "end it", "end this", "kill it", "abort it", "drop it", "leave it", "scrap it", "skip it", "exit", "okay, cancel it", "okay, stop it", "sure, forget it", "don't delete it"] {
            for asked in ["Forget everything you asked LordMouse to remember, and your past tasks", "Press Cancel order", "Press Stop sharing", "Press Stop", "Choose Quit", "Press End call", "Press Exit without saving", "Press Kill process", "Press Abort", "Press Drop table", "Press Leave meeting", "Press Skip", "Press Delete basket", "Press Scrap this", "Right-click Cancel"] { #expect(!Talk.doesIt(said, asked: asked), "\(said) at \(asked)") }
            #expect(!Talk.saysYes(said), "\(said)")
        }
    }

    /// Only a plain yes of the person's own lets something risky go ahead.
    @Test func aYesToSomethingRiskyMustBeThePersons() {
        func reply(_ said: String, _ change: (inout Talk.Asked) -> Void = { _ in }) -> Talk.Reply {
            var m = Talk.Asked(); m.after = 3; m.sure = 0.9; change(&m)
            return Talk.reply(said, route(.asking, said, own: m.own), asked: ["Send the message to Anna"], m)
        }
        for said in ["yes", "Yes, please.", "okay", "go ahead", "send it"] { #expect(reply(said) == .yes, "\(said)") }
        // A yes that belongs to words said to a colleague a moment ago. With its name, or the shortcut held, it can only be the person's.
        #expect(reply("yes") { $0.yesBefore = true } == .hint(.button) && reply("send it") { $0.yesBefore = true } == .hint(.button))
        #expect(reply("yes") { $0.yesBefore = true; $0.surely = true } == .yes && reply("no") { $0.yesBefore = true } == .no)
        // A song, others, noise, its own voice, and one from before the question.
        for said in ["yes", "okay", "send it", "yes, send it", "yes, the first one", "that's fine"] {
            #expect(reply(said) { $0.playing = true } == .hint(.button) && reply(said) { $0.people = true } == .hint(.button) && reply(said) { $0.needsButton = true; $0.surely = true } == .hint(.button), "\(said)")
        }
        for said in ["yes", "okay"] { #expect(reply(said) { $0.sure = 0.4 } == .hint(.unsure) && reply(said) { $0.own = true } == .hint(.unsure) && reply(said) { $0.after = -1 } == .hint(.plainly), "\(said)") }
        #expect(reply("yes") { $0.sure = 0 } == .yes)      // a recogniser that doesn't tell
        // "Okay" long after the question is said to somebody else. "Yes" isn't, and with the name in front neither is.
        #expect(reply("okay") { $0.after = 40 } == .hint(.plainly) && reply("send it") { $0.after = 40 } == .hint(.plainly) && reply("yes") { $0.after = 40 } == .yes && reply("okay") { $0.after = 40; $0.surely = true } == .yes)
        #expect(reply("yes") { $0.surely = true; $0.playing = true; $0.people = true } == .yes)
        for said in ["yes, the first one", "that's fine", "yeah go ahead"] { #expect(reply(said) == .hint(.plainly) && reply(said) { $0.surely = true } == .hint(.plainly), "\(said)") }
        for said in ["Yeah, he told me", "Coffee?", "he told me yesterday"] { #expect(reply(said) == .talk, "\(said)") }
        // A no always counts, however it was heard.
        for said in ["no", "nope", "not yet", "cancel that", "नहीं"] {
            #expect(reply(said) == .no && reply(said) { $0.people = true; $0.playing = true; $0.own = true; $0.after = -2; $0.sure = 0.1; $0.needsButton = true } == .no, "\(said)")
        }
        for said in ["No, don't send it", "I said no", "yes, but don't send it", "not that one"] { #expect(reply(said) == .no, "\(said)") }
        // In more words it may be for whoever else is talking.
        #expect(reply("No, I don't") { $0.people = true } == .hint(.plainly) && reply("No, I don't") { $0.people = true; $0.surely = true } == .no)
        for said in ["stop", "Oh my god, stop!", "cancel everything"] { #expect(reply(said) == .stopAll && reply(said) { $0.people = true; $0.own = true } == .stopAll, "\(said)") }
        #expect(reply("goodbye") == .end && reply("bye") == .hint(.plainly) && reply("goodbye") { $0.people = true } == .hint(.plainly) && reply("stop listening") { $0.people = true } == .end && reply("bye") { $0.surely = true } == .end)
        #expect(reply("um") == .nothing && reply("") == .nothing && reply("wait") == .nothing)
    }

    @Test func onlyAPlainYesSaysThatItWasForLordMouse() {
        for said in ["no, that was for Rosa", "No, it was for my brother", "I was talking to Rosa", "that was meant for Rosa", "no, that's for him", "it wasn't for you", "no", "nope", "no it wasn't", "that wasn't for you", "I'm not talking to you", "stop", "never mind"] { #expect(Talk.wasForMe(said) == false, "\(said)") }
        for said in ["yes, it was for you", "Yes, I was talking to you", "yes", "Yes.", "yes please", "it was", "yes it was", "yes, that was for you"] { #expect(Talk.wasForMe(said) == true, "\(said)") }
        Words.$ownCodes.withValue(["hi"]) { #expect(Talk.wasForMe("हाँ") == true) }
        // People say these to each other all the time.
        for said in ["yeah", "yep", "okay", "sure", "go ahead", "yes yes yes", "yes I know", "the blue one"] { #expect(Talk.wasForMe(said) == nil, "\(said)") }
    }

    @Test func wasThatForMeIsAnsweredOutLoud() {
        func mine(_ said: String, _ w: Talk.Wonder = .asks, _ set: (inout Talk.Aside) -> Void = { _ in }) -> Talk.Mine { var m = Talk.Aside(); m.sure = 0.9; set(&m); return Talk.isMine(said, about: "the blue one", w, m) }
        // With nobody else heard, any yes is for whoever asked. What begins with one and goes on is something else.
        for said in ["yes", "yeah", "Yep.", "okay", "OK", "sure", "go ahead", "do it", "yes yes yes", "of course", "that's right", "The blue one."] { #expect(mine(said) == .yes && mine(said, .again) == .yes, "\(said)") }
        for said in ["Yeah, he told me", "yes I know", "open Notes"] { #expect(mine(said) == .nothing, "\(said)") }
        #expect(mine("no") == .no && mine("no", .byName) == .no && mine("no", .leaves) == .nothing && mine("no") { $0.working = true } == .no && mine("stop") { $0.working = true } == .nothing)
        // One it isn't sure of is asked for once more.
        for said in ["yes", "okay"] { #expect(mine(said) { $0.sure = 0.4 } == .ask(.again), "\(said)") }
        // Among people, over a video, or just after a yes to somebody, it takes the name.
        for said in ["yes", "yeah", "okay", "go ahead"] {
            #expect(mine(said, .byName) == .ask(.byName) && mine(said) { $0.people = true } == .ask(.byName) && mine(said) { $0.playing = true } == .ask(.byName), "\(said)")
            #expect(mine(said, .byName) { $0.surely = true; $0.people = true } == .yes, "\(said)")
        }
        #expect(mine("okay") { $0.yesBefore = true } == .ask(.byName) && mine("yes") { $0.yesBefore = true } == .yes)
        // "Go ahead" is for a task that waits, and "okay" for the question.
        for said in ["go ahead", "carry on"] { #expect(mine(said) { $0.working = true; $0.waits = true; $0.surely = true } == .nothing, "\(said)") }
        #expect(mine("okay") { $0.working = true; $0.waits = true } == .yes)
        // From before the question, or when nothing was asked.
        #expect(mine("yes") { $0.after = false } == .nothing && mine("okay", .leaves) { $0.surely = true } == .nothing)
    }

    @Test func shortAnswersToItsQuestionAreHeard() {
        let q = "Which profile should I use: Avery or Rowan?", title = "What should the title be?"
        for said in ["yes", "no", "Rowan", "nothing", "no thanks"] { #expect(Talk.answers(said, q), "\(said)") }
        #expect(Talk.offers("Rowan.", q) && !Talk.offers("yes", q) && !Talk.offers("Profile", q))
        for said in ["he told me", "which", "the blue one", "Profile"] { #expect(!Talk.answers(said, q), "\(said)") }
        #expect(Talk.route(.idle, "nothing", speaking: "", own: false, sure: 1, question: title) == .request("nothing") && Talk.route(.idle, "stop", speaking: "", own: false, sure: 1, question: title) == .leave)
        #expect(isRequest(Talk.route(.idle, "no thanks", speaking: "", own: false, sure: 1, question: title)))
        let send = "Shall I send it now?"
        for m in [Talk.Mode.idle, .speaking] { #expect(Talk.route(m, "Not yet.", speaking: "", own: false, sure: 1, question: send) == .request("Not yet")) }
        #expect(Talk.route(.speaking, "not yet", speaking: send, own: true, sure: 1, question: send) == .quiet)
        #expect(Talk.route(.speaking, "no", speaking: "Shall I add milk too?", own: false, sure: 1, question: "Shall I add milk too?") == .request("no"))
        // "One minute" is the answer when it asked how long.
        for (said, q, goes) in [("one minute", "How long should the timer be?", true), ("a minute", "How many minutes should it wait?", true), ("one minute", title, false), ("wait", "How long should the timer be?", false), ("give me a minute", "How long should the timer be?", false)] {
            #expect(isRequest(Talk.route(.idle, said, speaking: "", own: false, sure: 1, question: q)) == goes, "\(said): \(q)")
        }
    }

    @Test func aHalfSentenceWaitsForItsEnd() {
        for t in ["Open Chrome and", "search for the", "Send a message to", "Open the folder called"] { #expect(Talk.dangling(t), "\(t)") }
        for t in ["Open Chrome", "Stop.", "and", "Search for cricket scores", "Turn it on", "Sign in", "What is this about?"] { #expect(!Talk.dangling(t), "\(t)") }
        for (half, then) in [("Send it to", "stop"), ("open the file and", "no"), ("write to Rosa that", "wait, stop"), ("send the", "cancel that"), ("Delete the", "Stop!"), ("Press the", "wait"), ("play the second", "never mind"), ("schick das an", "stopp"),
            ("Add milk, eggs and", "stop listening"), ("write to", "End the conversation."), ("Reply with yes or", "stop"), ("Reply with yes or", "cancel that"), ("Reply with yes and", "no")] { #expect(Talk.takesBack(half, then), "\(half) … \(then)") }
        for (half, then) in [("Press the", "stop"), ("click the", "no"), ("Hit the", "cancel"), ("select a", "stop"), ("write to Rosa that", "I can't stop"), ("send it to", "Rosa"), ("open the", "stop watch"), ("send the", "yes"),
            ("Add milk, eggs and", "that's all"), ("Add milk, eggs and", "That's all, thanks."), ("write to Rosa and", "goodbye"), ("Reply with yes or", "no"), ("say yes please or", "No thanks.")] { #expect(!Talk.takesBack(half, then), "\(half) … \(then)") }
    }
}

/// What is said right after a stop.
@Suite(.serialized) struct AfterAStopTests {
    @Test func whatIsLeftOfAStopIsNoRequest() {
        for s in ["not that window", "Not the browser.", "don't send it", "Please don't send that email", "No, don't open that", "don't press anything", "I don't want that window", "I don't want to send that email", "that's the wrong window", "you opened the wrong app", "wrong file", "it's the wrong tab", "No, not that one. Don't send it.", "Don't send it, please", "No, don't, not that one"] { #expect(Meant.turnsDown(s) && Meant.complains(s) && Meant.leftOfAStop(s), "\(s)") }
        for s in ["I didn't ask you to open the browser", "I didn't say that", "You misheard me", "leave my files alone"] { #expect(!Meant.turnsDown(s) && Meant.complains(s) && Meant.leftOfAStop(s), "\(s)") }
        for s in ["deleting my files", "opening all these windows", "typing in that window", "clicking on everything", "reading that to me", "moving my mouse around", "using my mouse", "downloading that file", "for a minute", "for now", "until I say so", "before you send the email", "with the mouse", "right there on that page"] { #expect(!Meant.complains(s) && Meant.leftOfAStop(s), "\(s)") }
        for s in ["not that one, the other one", "I don't want that window, go back", "not the old ones, but go on", "open the other window", "Don't forget the attachment", "not only the first one", "don't stop", "fix the wrong number", "what's wrong with my printer?", "make the text bigger", "use the other browser", "with the mouse, draw a circle", "I want the other window", "go back", "What did I say?", ""] { #expect(!Meant.turnsDown(s) && !Meant.complains(s) && !Meant.leftOfAStop(s), "\(s)") }
    }
    @Test func onlyWhatPlainlyAsksCountsThen() {
        for (said, m) in [("the task", Meant.unsure), ("Mouse.", .unsure), ("the blue one", .unsure), ("the download now", .unsure), ("leave that window open", .unsure), ("make the text bigger", .likely), ("mute it", .likely), ("what time is it in Tokyo", .likely), ("can you open the settings", .likely), ("I want the other window", .likely)] {
            #expect(Meant.afterAStop(said, Meant.byWords(said)) == m, "\(said)")
        }
    }

    /// As macOS' recogniser told of them on 28 December 2026.
    @Test func aYesThatWasSomethingElseAtFirstIsAskedForAgain() {
        #expect(Talk.wavered(["Yeset"], to: "Yes.") && Talk.wavered(["Yeset", "Yes."], to: "Yes.") && Talk.wavered(["Yet", "Yes"], to: "Yes"))
        for seen in [["Yes"], ["Ye", "Yes", "Yes."], []] { #expect(!Talk.wavered(seen, to: "Yes."), "\(seen)") }
        #expect(!Talk.wavered(["Yes", "Yes, please"], to: "Yes, please.") && !Talk.wavered(["Yeah", "Yeah."], to: "Yeah."))
        #expect(!Talk.wavered(["Not", "No"], to: "No."))      // a no always counts
        // The same yes, spelled another way, or another yes on the way, in any language.
        let same = [("es", "Si", "Sí."), ("it", "Si", "Sì."), ("hi", "हां", "हाँ"), ("hi", "हा", "हाँ"), ("en", "Yeah", "Yes."), ("en", "Okay", "OK."),
                    ("ja", "はいお願いします", "はい、お願いします。"), ("zh", "好的没问题", "好的，没问题。"), ("ko", "네 해주세요", "네 해 주세요")]
        for (code, seen, said) in same { Words.$ownCodes.withValue([code]) { #expect(Talk.isYes(said) && !Talk.wavered([seen], to: said), "\(seen) \(said)") } }
        for (code, seen, said) in [("ja", "はいた", "はい"), ("de", "Jacke", "Ja.")] { Words.$ownCodes.withValue([code]) { #expect(Talk.wavered([seen], to: said), "\(seen) \(said)") } }
        // Said with its name, first or last.
        for seen in [["LordMouse", "LordMouse, yeset"], ["Hey LordMouse, yeset"], ["LordMouse yeset"], ["LordMouse, yet"]] { #expect(Talk.wavered(seen, to: "LordMouse, yes."), "\(seen)") }
        #expect(Talk.wavered(["Yeset", "Yeset LordMouse"], to: "Yes, LordMouse."))
        for seen in [["Lord", "Lord Mouse", "LordMouse, ye", "LordMouse, yes"], ["Hey", "Hey Lord", "Hey LordMouse"], ["LordMouse"], []] { #expect(!Talk.wavered(seen, to: "LordMouse, yes."), "\(seen)") }
        #expect(!Talk.wavered(["Ye", "Yes", "Yes Lord", "Yes load mouse"], to: "Yes, LordMouse.") && !Talk.wavered(["LordMouse, note"], to: "LordMouse, no."))
        // It is never "the recogniser doesn't tell", as with the older one: that would let the yes through.
        #expect(Talk.unsure > 0 && Talk.unsure < Talk.sureYes)
    }
}
