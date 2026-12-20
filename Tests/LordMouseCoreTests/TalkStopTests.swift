import Testing
@testable import LordMouseCore

private typealias I = Talk.Intent
private func route(_ m: Talk.Mode, _ s: String, _ speaking: String = "") -> I { Talk.route(m, s, speaking: speaking, own: false, sure: 1) }
private func isRequest(_ i: I) -> Bool { if case .request = i { return true }; return false }
private func isSteer(_ i: I) -> Bool { if case .steer = i { return true }; return false }

/// Stops in more words than one, and in the middle of what others say.
@Suite(.serialized) struct TalkStopTests {
    @Test func callingATaskOffNeverMakesItGoOn() {
        for said in ["shut up", "be quiet", "Quiet!", "quit it", "knock it off", "cut it out", "call it off", "cancel this task", "cancel that", "Cancel it.", "stop now", "stop this", "Stop the task!", "stop everything", "stop right there", "no", "nope", "don't", "don't do that", "enough", "that's enough", "forget it",
            "nein", "नहीं", "いいえ", "stop", "bye"] {
            for sure: Float? in [nil, 0.4, 1] { #expect(Talk.order(said, sure: sure) == .stop, "\(said)") }
            #expect([.stop, .end].contains(route(.working, said)), "\(said)")
        }
        for said in ["wait", "no wait", "not yet", "hold on", "todavía no", "nog niet", "まだ", "अभी नहीं"] {
            #expect(Talk.order(said) == .pause && route(.working, said) == .pause, "\(said)")
        }
        for said in ["not yet", "todavía no", "まだ"] { #expect(route(.asking, said) == .no, "\(said)") }
        // A no counts even when the question itself has that word in it.
        #expect(route(.asking, "no", "¿Pulsar algo a lo que la app no ha puesto nombre (botón)?") == .no && route(.asking, "cancel that") == .no)
        for said in ["carry on", "CarryOn."] { #expect(Talk.order(said) == .resume, "\(said)") }
        // Only a guess at a word is taken for a misheard "stop". One that was typed, or clearly said, is what it is.
        for said in ["sort", "start", "shop", "top", "draw", "store"] { #expect(Talk.order(said, sure: 0.45) == .stop && Talk.order(said) == nil && Talk.order(said, sure: 0.95) == nil, "\(said)") }
        for said in ["Don't send it", "do not press that", "no, the other one", "No the other one", "stop sending them", "nein, das andere", "いいえ、別の方", "stop, use the blue one"] { #expect(Talk.refuses(said), "\(said)") }
        for said in ["No, don't stop!", "don't stop", "use the blue one", "nothing else", "make it shorter", "stopwatch first", "cancellation policy too", "don't forget the attachment", "not only the first one, all of them", "no rush, but use the blue one",
            "never mind the typo, carry on", "stop at page three", "para el viernes también", "para o João também", "deixa em azul", "stop het in de map Werk", "halt die Zeile fett", "alto contraste",
            "違う色にして", "别忘了附件", "别的颜色", "不同的颜色", "아직 안 된 것도"] { #expect(!Talk.refuses(said) && Talk.order(said) == nil, "\(said)") }
    }

    @Test func itStopsOrGoesWhenTold() {
        // While it works, all of these end the task. None of them is a change of plan.
        for said in ["stop it now", "stop stop stop", "Stop, stop!", "can you stop", "could you please stop now", "stop what you're doing", "I said stop", "please stop it", "that's enough now", "okay stop please", "just stop",
            "shut up", "be quiet", "go away", "leave me alone", "cancel everything", "cancel it now", "stop working", "stop reading", "you can stop now", "I want you to stop", "stop already"] { #expect(route(.working, said) == .stop, "\(said)") }
        // With nothing under way they send it away.
        for said in ["stop", "cancel", "never mind", "stop it now", "you can stop now", "that's enough", "nothing", "nothing else", "no thanks", "go away", "shut up", "leave it", "I'm not talking to you", "that wasn't for you", "stop, stop"] { #expect(route(.idle, said) == .leave, "\(said)") }
        for said in ["stop listening", "can you stop listening please", "stop listening to me", "that's all for now", "no, that's all"] { for m in [Talk.Mode.idle, .working, .speaking] { #expect(route(m, said) == .end, "\(said)") } }
        // Words that only begin like it are for doing something. So is "cancel that": it can be about what is on screen.
        for said in ["stop the music", "stop at page three", "that's not enough", "stop sharing my screen", "cancel that", "cancel my order", "nothing in the first column", "enough space for two more rows", "leave it blank"] { #expect(isRequest(route(.idle, said)), "\(said)") }
        for said in ["stop at page three", "that's not enough", "stop the music", "leave it blank"] { #expect(isSteer(route(.working, said)), "\(said)") }
        // While LordMouse talks, a stop cuts it short and it goes on listening. Sent away, it goes.
        for said in ["stop", "that's enough", "shut up", "stop stop", "stop reading"] { #expect(route(.speaking, said, "The weather is fine") == .quiet, "\(said)") }
        for said in ["go away", "I'm not talking to you"] { #expect(route(.speaking, said, "The weather is fine") == .leave, "\(said)") }
        // With something else around it.
        for said in ["Oh my god, stop!", "Wait, stop!", "Hold on, stop.", "Ugh, stop.", "No no, don't do that, stop!", "Stop! Stop it! No!", "Make it stop.", "Stop, that's wrong.", "Stop, I didn't say that.", "Stop. That's not what I asked for.", "I said, stop!", "Send it to Anna. Stop!",
            "That's enough, thanks.", "Stop, not that one", "You opened the wrong window, stop!", "Nein, stopp!", "stop, please, stop"] {
            #expect(route(.working, said) == .stop && route(.idle, said) == .leave && route(.asking, said) == .no && route(.speaking, said, "The weather is fine") == .quiet, "\(said)")
            #expect(Talk.order(said) == .stop && Talk.stopsAll(said) && Talk.saysStop(said) && Talk.holdsBack(said), "\(said)")
        }
        // About another moment, about somebody else, the last of several steps, or a change.
        for said in ["When the song ends, stop", "If it asks for money, stop", "Scroll down, then stop", "Press play, wait ten seconds, stop", "He said, stop", "She told me: stop!", "Music. Stop.", "The video, stop", "Stop, use the blue one", "Stop. Open Calculator.", "Stop, the blue one", "after page three, stop"] {
            #expect(![.stop, .end, .ignore].contains(route(.working, said)) && ![.leave, .end].contains(route(.idle, said)) && !Talk.saysStop(said) && !Talk.stopsAll(said), "\(said)")
        }
        // Not talking to it says nothing about the task.
        for said in ["I'm not talking to you", "that wasn't for you"] { #expect(route(.working, said) == .ignore, "\(said)") }
    }

    @Test func itIsToldInTheWordsPeopleUse() {
        for said in ["stop man", "okay stop then", "stop, bro", "cancel that please", "okay, cancel that, bro", "stop the current task", "cancel my request", "end this job", "stop this task immediately", "abort the whole thing", "kill the task", "drop the last request", "stop working on this task",
            "forget about it", "drop it", "leave it alone", "leave that", "quit", "exit", "never mind that", "scrap that", "end it", "abort mission", "cancel all of it", "stop all of it", "stop your work", "just quit it", "please don't", "no, bro", "go away, man", "shut up already, man"] {
            #expect(Talk.order(said) == .stop && Talk.order(said, sure: 1) == .stop && route(.working, said) == .stop && route(.asking, said) == .no && Talk.holdsBack(said), "\(said)")
        }
        for said in ["stop man", "okay, cancel that, bro", "stop the current task", "cancel my request", "end this job", "kill the task", "cancel all of it", "abort mission"] { #expect(Talk.saysStop(said) && (Talk.stopsAll(said) || said.contains("cancel that")), "\(said)") }
        for said in ["drop it", "leave it alone", "end it", "quit it", "no, bro", "never mind that", "forget about it"] { #expect(!Talk.saysStop(said), "\(said)") }
        // About something on screen, or a step like any other.
        for said in ["stop the print job", "cancel my order", "stop the other task", "kill the process", "finish the task", "leave that window open", "drop it in the folder", "quit Excel", "exit full screen", "end the call", "stop the timer at ten", "forget the second line"] {
            #expect(isSteer(route(.working, said)) && isRequest(route(.idle, said)) && !Talk.saysStop(said), "\(said)")
        }
        for said in ["stop the task", "cancel this task", "abort mission", "quit", "exit", "okay, stop, man", "drop it", "never mind that"] { #expect(route(.idle, said) == .leave, "\(said)") }
        for said in ["cancel that", "cancel my order", "end the task"] { #expect(isRequest(route(.idle, said)) && !Talk.asksNothing(said), "\(said)") }
        for said in ["stop", "no", "wait", "never mind", "bye", "I'm finished", "nothing, thanks"] { #expect(Talk.asksNothing(said), "\(said)") }
        // What people say when something goes wrong is no answer.
        #expect(!Talk.holdsBack("oh no") && Talk.holdsBack("no, man") && route(.asking, "oh no") == .ignore)
        for said in ["Stop task", "cancel task", "End task.", "stop the task please", "Actually, no", "Uh, no", "Hmm, no.", "Um, no", "sorry, no", "nah", "don't do anything", "Don't go on", "do not continue", "stop this instant", "quit that", "end that", "shut it down", "no more", "that'll do", "I've had enough", "terminate it", "I changed my mind", "Stop typing!", "stop clicking"] {
            #expect(route(.working, said) == .stop && Talk.order(said) == .stop && route(.asking, said) == .no, "\(said)")
        }
        // With nothing under way "end task" is a button like any other.
        for said in ["end task", "cancel task", "shut it down", "I changed my mind"] { #expect(isRequest(route(.idle, said)), "\(said)") }
        for said in ["no more", "I changed my mind", "that'll do"] { #expect(Talk.mildlyStops(said), "\(said)") }
        #expect(!Talk.mildlyStops("stop") && !Talk.mildlyStops("cancel that"))
    }

    @Test func aStopCountsInTheMiddleOfOtherTalk() {
        for t in ["Stope.", "It was raining the whole evening, so nobody wanted to go out again. Stope. My brother called us at 9, and he talked about his new office in the city."] { #expect(Talk.halts(t), "\(t)") }
        for (said, after) in [("He told me yesterday. Stop!", ""), ("He told me yesterday. Stop! And then we went home.", "And then we went home."), ("He told me yesterday. Stop …", ""), ("No no, stop, that's not it", "that's not it"),
            ("Can you pass me the salt? Stop! Thanks.", "Thanks."), ("And then we went home, stop, stop, that's wrong", "that's wrong"), ("Not that one. Stop! Open Calculator instead.", "Open Calculator instead."),
            ("It rained all day. Stop it now! We stayed in.", "We stayed in."), ("Oh no, that's the wrong file, it shouldn't delete that, stop!", ""), ("I was at the bus stop. It rained. Stop! So we left.", "So we left."), ("We had dinner. Stop, stop, stop! It was nice.", "It was nice."),
            ("कल मिलते हैं. रुको! ठीक है.", "ठीक है.")] {
            #expect(Talk.stopInside(said) == after && Talk.halts(said), "\(said)")
        }
        for said in ["He said, stop!", "And then he said. Stop. And I laughed.", "She was like, stop, and I laughed", "We stopped. Then he said stop. And I laughed.", "When the song ends, stop.", "Open the recorder. Stop. Save it.", "Press play, wait a minute, stop, and go back",
            "No, stop. Use the blue one.", "Wait. Stop. Use the blue one.", "Music. Stop.", "I was at the bus stop. It rained.", "Go to the shop. Stop by the bank. Come home.", "We ate. That's enough. Let's go home.", "He called. Never mind. Let's go.", "He told me yesterday", "open Notes, then Calculator", "", "..."] {
            #expect(Talk.stopInside(said) == nil, "\(said)")
        }
        for (said, rest) in [("Stop! Open Calculator.", "Open Calculator."), ("stop, use the blue one", "use the blue one"), ("Stop it. Stop. Open Notes", "Open Notes"), ("Stop.", nil), ("stop stop stop", nil), ("Stop the music", nil), ("Open Notes. Stop.", nil), ("", nil)] as [(String, String?)] {
            #expect(Talk.afterFirstStop(said) == rest, "\(said)")
        }
        for (said, rest) in [("Stop! Open Calculator.", "Open Calculator."), ("Oh no, wait, stop! No, not that one. Open Calculator.", "Open Calculator."), ("Stop", nil), ("Open Calculator", nil), ("no, the blue one", nil)] as [(String, String?)] { #expect(Talk.pastTheStop(said) == rest, "\(said)") }
        // By itself, or with words around it that say no more, it is a stop as it always was, and not one inside something.
        for said in ["Stop.", "stop stop stop", "stop it now"] { #expect(Talk.stopInside(said) == nil, "\(said)") }
        Words.$ownCodes.withValue(["hi"]) {
            for said in ["stop", "Stop it and then", "stop and bought some milk", "Please stop now", "Stop, that's wrong", "no stop it", "रुको", "stop what you're doing", "can you stop it now", "stop stop stop he said", "stop I said so", "Stop doing that and he left", "रुको और फिर वह घर गया"] { #expect(Talk.beginsWithStop(said), "\(said)") }
        }
        for said in ["to stop", "stop the music", "stop button", "stops when you say so", "stop at page three", "open Notes", "", "stop Spotify", "Stop adding them to the basket and open the mail", "stop using Chrome", "stop once you have five", "stop as soon as it rains", "stop and open the mail", "you should stop", "रुको मत"] { #expect(!Talk.beginsWithStop(said), "\(said)") }
        // Statements and questions with the word in them, which people say in the middle of a talk.
        for said in ["Smoking is bad for you. You should stop. Your lungs will thank you.", "It rattles. It should stop now. It's old.", "We got off. What stop is this? I don't know.", "You never listen. I told you to stop. And you went on."] { #expect(Talk.stopInside(said) == nil && !Talk.halts(said), "\(said)") }
        // Said first, and followed by talk that asks for nothing.
        for said in ["Stop. And then he went home.", "Stop, that's wrong", "Stop! He told me yesterday."] { #expect(Talk.halts(said), "\(said)") }
        for said in ["Stop. Open Calculator.", "stop, use the blue one", "Stop the music"] { #expect(!Talk.halts(said), "\(said)") }
    }

    /// Somebody talks on, and each breath gives a few words. Those before them tell what a "stop" is about.
    @Test func aStopBetweenTwoBreathsGoesByWhatWasSaidBefore() {
        for (before, now, after) in [("", "Stop.", ""), ("", "stop it now", ""), ("", "Please stop.", ""), ("", "Can you stop that?", ""), ("", "Stop! He told me.", "He told me."), ("He told me yesterday.", "Stop.", ""), ("He told me yesterday.", "Stop, stop.", ""), ("And then we went home.", "Stop. And", "And"),
            ("I like it.", "Stop!", ""), ("We had dinner. It was nice, thank you.", "Stop.", ""), ("He told me yesterday.", "went home. Stop.", ""), ("Did you see that?", "I said stop!", ""), ("I told him to.", "Stop! Stop!", ""), ("कल मिलते हैं", "रुको", ""), ("બરાબર છે", "રોકો", ""),
            ("And then we all went home. And Tom. And home, and my sister made dinner. And for everybody", "Stop", ""),
            // Others break off anywhere, and then it is no sentence of theirs.
            ("He went to the corner and.", "Stop.", ""), ("I went to the.", "Stop!", ""), ("And then we.", "Stop!", ""), ("So we had a very.", "Stop it!", ""), ("And then we went to.", "Stop!", ""), ("He told the.", "Stop!", ""), ("Louder.", "Stop!", ""), ("Open the window.", "Stop!", ""),
            ("After that he went home.", "Stop!", ""), ("When we got there it was closed.", "Stop.", ""), ("If you ask me it has always worked like that before, for everybody.", "Stop!", ""), ("I said.", "Stop!", ""), ("I told you.", "Stop!", ""), ("Can you.", "Stop?", ""), ("Let's.", "Stop.", ""), ("You have to.", "Stop.", ""), ("I want you to.", "Stop.", ""), ("Did you see that?", "Stop!", ""),
            // The second one counts, whatever came before the first.
            ("He said. Stop!", "Stop!", ""), ("When the song ends. Stop.", "Stop!", ""), ("The bus. Stop.", "Stop.", "")] {
            #expect(Talk.stopAfter(before, now, fresh: true) == after, "\(before) | \(now)")
        }
        for (before, now) in [("She was like.", "Stop!"), ("He told me.", "Stop!"), ("He wants me to.", "Stop."), ("I had to make him.", "Stop."), ("Did the rain.", "Stop?"), ("When the song.", "ends, stop."), ("If it gets.", "too hot, stop."), ("The music.", "Stop."), ("And if it rains.", "Stop."), ("Once it's loaded.", "Stop."), ("Until it has finished.", "Stop."), ("I can't.", "Stop."), ("The next.", "Stop."),
            ("I told him to.", "Stop."), ("We wait at the bus.", "Stop."), ("And then he said.", "Stop."), ("It just won't.", "Stop."), ("When the song ends.", "Stop."), ("", "Stop the music."), ("", "Stop, use the blue one."), ("", "You should stop."), ("", "to stop"),
            ("He told me yesterday.", "And then we went home."), ("He told me yesterday. Stop", "the music is too loud"), ("", "never mind"), ("That's all.", "That's enough."), ("", ""), ("", "…"), ("Stop!", "")] { #expect(Talk.stopAfter(before, now, fresh: true) == nil, "\(before) | \(now)") }
        // Without a breath between them, the last word or two of the look before are heard once more, and the sentence goes on.
        for (before, now, stops) in [("He told me yesterday", "yesterday. Stop.", true), ("It was raining the whole evening", "evening. Stop!", true), ("we went home and stop", "Stop.", false), ("If it gets too", "too hot, stop.", false), ("When the song is", "is over, stop.", false), ("He told me to", "to stop.", false), ("We waited at the bus", "bus stop.", false), ("and she went to the", "the stop.", false)] {
            #expect((Talk.stopAfter(before, now, fresh: false) != nil) == stops, "\(before) | \(now)")
        }
        for (before, now, fresh, all, from) in [("He told me yesterday.", "Yesterday, stop", false, "He told me, Yesterday, stop", 12), ("Really?", " yes ", true, "Really? yes", 8), ("", "stop", true, "stop", 0), ("Stop.", "stop", false, "stop", 0), ("Stop!", "Stop!", true, "Stop! Stop!", 6), ("He left.", "Left, yes.", true, "He left. Left, yes.", 9)] {
            #expect(Talk.joined(before, now, fresh: fresh) == (all, from), "\(before) | \(now)")
        }
    }

    /// Others can break off after any word as somebody says stop.
    @Test func hardlyAnyWordsOfOthersKeepAStopFromCounting() {
        let talk = "We drove up to the lake on Saturday and it was a lot colder than I had hoped. My sister brought the big tent, but nobody had thought of the poles, so we slept in the car. In the morning a man from the shop lent us a stove and we made coffee. They say it will be warmer next week, and then I would like to go again with the kids, if the road is open. Tom has found a cheap boat, and he wants to paint it blue before the summer. Have you been there since they closed the old bridge? I think you would love it."
        let w = talk.split(separator: " ").map(String.init)
        var all = 0, lost: [String] = []
        for end in 2..<w.count { for n in [2, 4, 6] where end >= n {
            all += 1
            let before = w[(end - n)..<end].joined(separator: " ").trimmingCharacters(in: .init(charactersIn: ".,?")) + "."
            if Talk.stopAfter(before, "Stop!", fresh: true) == nil { lost.append(before) }
        } }
        #expect(all > 280 && lost.count * 100 <= all * 12, "\(lost.count) of \(all): \(lost)")
        // Said twice, all of them count.
        for b in lost { #expect(Talk.stopAfter(b, "Stop! Stop!", fresh: true) != nil || Talk.stopAfter(b + " Stop!", "Stop!", fresh: true) != nil, "\(b)") }
        let openings = ["So nobody wanted to go and", "And then we", "I went to the", "So she and I", "It's for my", "He said that he", "And it will", "After that he went home.", "Before that we lived in Rome.", "If you ask me, it's fine.", "Once I saw a bear.", "While you were out, he called.", "When I was young.", "Then we left.", "That's what she said.",
            "It tastes like", "That's how it goes.", "I don't know what it means.", "He never told me.", "At home.", "The video.", "On YouTube.", "A new phone.", "My email.", "The weather.", "What time is it?", "Can you open the window?", "Yes, tomorrow.", "He told me yesterday.", "We had dinner."]
        let gone = openings.filter { Talk.stopAfter($0, "Stop!", fresh: true) == nil }
        #expect(gone.count < 10, "\(gone)")
        for b in gone { #expect(Talk.stopAfter(Talk.joined(b, "Stop!", fresh: true).all, "Stop!", fresh: true) != nil, "\(b)") }
        // Sentences of others with the word in them, broken at any one place.
        let said = ["I was waiting at the bus stop.", "She told him to stop.", "It won't stop raining.", "When the song ends, stop.", "When the song is over, stop.", "I wish it would just stop.", "Does the train stop here?", "It came to a full stop.", "If it gets too hot, stop.", "The music has to stop.", "We get off at the next stop.",
            "I can't stop laughing.", "They had to stop.", "Let's stop here for lunch.", "Please don't stop.", "Where does this bus stop?", "Stop by the shop on your way.", "The car didn't stop.", "You should stop smoking.", "He yelled at me to stop.", "Once you get there, stop.", "The bus will not stop there.", "He kept going and did not stop.", "I want this noise to stop.",
            "Did the rain stop?", "I asked if we could stop.", "This is our stop.", "How do I make him stop?", "Will it ever stop?", "You have to make it stop."]
        var each = 0, taken: [String] = []
        for s in said { let w = s.split(separator: " ").map(String.init); for i in 1..<w.count {
            each += 1
            let before = w[..<i].joined(separator: " ").trimmingCharacters(in: .init(charactersIn: ",")) + ".", now = w[i...].joined(separator: " ")
            if Talk.stopAfter(before, now, fresh: true) != nil { taken.append("\(before) | \(now)") }
        } }
        #expect(taken.count * 100 <= each * 4, "\(taken.count) of \(each): \(taken)")
        // "Stop it!" shouted for as long as it takes.
        for n in 1..<13 { #expect(Talk.halts(String(repeating: "Stop it! ", count: n)), "\(n)") }
    }

    /// What the recogniser gives while somebody talks: all of it each time, and now and then something earlier written another way.
    @Test func theNewestWordsAreFoundThoughEarlierOnesChange() {
        var b = Talk.Breaths()
        #expect(b.newest("He told me").now == "He told me")
        b.breath("he told me yes today")
        for all in ["he told me yes today", "He told me yesterday."] { #expect(!b.stops(all, quiet: true), "\(all)") }
        #expect(b.newest("he told me yes today stop").now == "stop" && b.stops("he told me yes today stop", quiet: true))
        b.breath("he told me about it and")
        #expect(b.newest("He told me all about it, and stop").now == "stop" && b.stops("He told me all about it, and stop", quiet: true))
        // The words after it may still make something else of it: "stop by the shop".
        #expect(!b.stops("he told me about it and stop", quiet: false) && !b.stops("he told me about it and stop by the shop", quiet: true))
        b.breath("he wants me to")
        #expect(!b.stops("he wants me to stop", quiet: true))
        // What was there before the breath was looked at already.
        b.breath("he left. Stop")
        #expect(!b.stops("he left. Stop", quiet: true) && b.stops("he left. Stop. Stop it", quiet: true))
        // By its name, whatever comes before.
        b.breath("he wants me to")
        #expect(b.stops("he wants me to hey LordMouse stop", quiet: true))
    }
}
