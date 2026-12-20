import Testing
@testable import LordMouseCore

private func heard(_ m: Talk.Mode, _ s: String, _ speaking: String = "", own: Bool = false, sure: Float = 1, question: String? = nil) -> Talk.Intent {
    Talk.route(m, s, speaking: speaking, own: own, sure: sure, question: question)
}
private func isRequest(_ i: Talk.Intent) -> Bool { if case .request = i { return true }; return false }

@Test func aMisheardStopStillStops() {
    for w in ["soft", "stuff", "sauce", "saw", "tough", "draw", "Stopped.", "top", "stop"] {
        #expect(heard(.working, w, sure: 0.3) == .stop)
        #expect(heard(.speaking, w, "Opening the report now", sure: 0.3) == .quiet)
        #expect(heard(.asking, w, sure: 0.3) == .no)
    }
    // Only when said alone: inside a sentence they are ordinary words.
    #expect(heard(.working, "use the soft brush") == .steer("use the soft brush"))
}
@Test func aStrayWordIsNotARequest() {
    for w in ["sauce", "tough", "in", "soft", "her"] { #expect(heard(.idle, w, sure: 0.4) == .ignore) }
    #expect(isRequest(heard(.idle, "undo", sure: 0.3)) && isRequest(heard(.idle, "calculator", sure: 0.9)) && isRequest(heard(.idle, "open calculator", sure: 0.2)))
    #expect(heard(.idle, "no") == .ignore && heard(.idle, "wait") == .ignore)
    // Languages written without spaces: a whole sentence is not one word.
    #expect(isRequest(heard(.idle, "計算機を開いてください", sure: 0.2)) && heard(.idle, "はい", sure: 0.2) == .ignore)
}
@Test func itsOwnVoiceIsNeverARequest() {
    let saying = "Your request was cut off, so I did nothing. What should I do?"
    #expect(heard(.speaking, "or request was a", saying, own: true, sure: 0.9) == .ignore)
    #expect(heard(.working, "falls to this side", own: true) == .ignore && heard(.idle, "your whole still read", own: true) == .ignore)
    #expect(heard(.speaking, "stop", saying, own: true) == .quiet && heard(.working, "stop", own: true) == .stop && heard(.working, "wait", own: true) == .pause)
    #expect(heard(.asking, "yes", own: true) == .ignore && heard(.asking, "no", own: true) == .no)
    #expect(isRequest(heard(.speaking, "open the report", saying)))
    #expect(Talk.isEcho("pressed add to basket", of: "Pressed Add to basket. Do you want anything else?") && !Talk.isEcho("open calculator", of: "Pressed Add to basket."))
}
@Test func aStopOverItsOwnVoiceIsHeardAtOnce() {
    #expect(Talk.halts("stop") && Talk.halts("Stop it.") && !Talk.halts("don't stop the music") && !Talk.halts("soft"))
    #expect(Talk.halts("pressed add to stop", over: "Pressed Add to basket"))
    #expect(!Talk.halts("press stop", over: "Press Stop"))
    for w in ["stop", "Stop it.", "wait", "quiet", "goodbye", "cancel"] { #expect(Talk.interrupts(w)) }
    for w in ["open the report", "sauce", "yes", "carry on"] { #expect(!Talk.interrupts(w)) }
}
@Test func aYesMustBeClear() {
    #expect(heard(.asking, "Yes.") == .yes && heard(.asking, "go ahead") == .yes)
    #expect(heard(.asking, "yeah go ahead") == .ignore && heard(.asking, "yes I think the weather is nice") == .ignore)
    #expect(heard(.asking, "No, don't") == .no && heard(.asking, "delete it") == .ignore && heard(.asking, "goodbye") == .end)
    #expect(heard(.asking, "confirm", "Press Confirm order?") == .ignore && heard(.asking, "confirm") == .yes)
}
@Test func talkingWhileItWorks() {
    #expect(heard(.working, "wait") == .pause && heard(.working, "carry on") == .resume)
    #expect(heard(.idle, "That's all.") == .end && heard(.idle, "that’s all") == .end && heard(.idle, "um") == .ignore)
    #expect(heard(.idle, "Please scroll down.") == .request("scroll down"))
}
@Test func aOneWordAnswerToAQuestionIsHeard() {
    let q = "Which Chrome profile should I use: Avery or Rowan?"
    #expect(heard(.idle, "Rowan", sure: 0.4, question: q) == .request("Rowan") && heard(.idle, "no", sure: 0.4, question: q) == .request("no"))
    #expect(heard(.idle, "sauce", sure: 0.4, question: q) == .ignore && heard(.idle, "which", sure: 0.4, question: q) == .ignore)
    #expect(heard(.speaking, "Rowan", q, sure: 0.9, question: q) == .ignore && heard(.idle, "Rowan", own: true, question: q) == .ignore)
}
@Test func aPauseIsTimedFromTheSound() {
    // A quiet room, then a room with a fan: talking stands out in both, and the pause after it is counted.
    for room: Float in [0.0008, 0.012] {
        var h = Hush()
        func hear(_ l: Float, _ s: Double) { for _ in 0..<Int(s * 20) { h.hear(l, for: 0.05) } }
        hear(room, 3)
        #expect(h.quiet > 1.2)
        for _ in 0..<8 { hear(0.12, 0.3); #expect(h.quiet == 0); hear(room, 0.1) }     // words, with gaps between them
        hear(room, 1); #expect(h.quiet > 0.9 && h.quiet < 1.2)
        hear(room, 0.3); #expect(h.quiet > 1.2)
        hear(0.12, 0.1); #expect(h.quiet == 0)
    }
}

// MARK: the other languages

/// The one that matters most: what approves a risky step in one language is never a no, a stop or a wait in any other.
@Test func aYesInOneLanguageIsNeverANoInAnother() {
    func plain(_ l: [String]) -> Set<String> { Set(l.map(Words.plain)) }
    let goes = Words.all.flatMap { w in plain(w.yes).union(plain(w.resume)).map { (w.code, $0) } } + Talk.yes.union(Talk.resume).map { ("en", $0) }
    let holds = Words.all.flatMap { w in plain(w.no).union(plain(w.stop)).union(plain(w.pause)).map { (w.code, $0) } } + Talk.no.union(Talk.stop).union(Talk.pause).union(Talk.likeStop).map { ("en", $0) }
    for (a, go) in goes { for (b, hold) in holds { #expect(go != hold, "\(a) and \(b): \(go)") } }
    // Nor does it end or silence the conversation, and nothing is on both lists of one language.
    for w in Words.all {
        #expect(plain(w.yes).isDisjoint(with: plain(w.end + w.quiet + w.noise + w.alone)), "\(w.code)")
        #expect(plain(w.resume).isDisjoint(with: plain(w.end + w.quiet + w.noise)), "\(w.code)")
        #expect(plain(w.alone).isDisjoint(with: plain(w.no + w.stop + w.pause)), "\(w.code)")
        // A yes that is a command, an app or an ordinary request by itself would be guessing.
        Words.$ownCodes.withValue([w.code]) { for y in w.yes { #expect(Language.instant(y) == nil, "\(w.code): \(y)") } }
    }
}

@Test func theControlWordsWorkInEveryLanguage() {
    for w in Words.all {
        Words.$ownCodes.withValue([w.code]) {
            for y in w.yes {
                #expect(heard(.asking, y) == .yes && heard(.asking, y + ".") == .yes, "\(w.code): \(y)")
                // Never over LordMouse's own voice, and never when LordMouse is saying it.
                #expect(heard(.asking, y, own: true) == .ignore && heard(.asking, y, "… \(y) …") == .ignore, "\(w.code): \(y)")
            }
            for n in w.no { #expect(heard(.asking, n) == .no && heard(.asking, n, own: true) == .no, "\(w.code): \(n)") }
            for s in w.stop { #expect(heard(.working, s, own: true, sure: 0.2) == .stop && heard(.asking, s) == .no && Talk.halts(s) && Talk.interrupts(s), "\(w.code): \(s)") }
            for p in w.pause where !w.stop.contains(p) { #expect(heard(.working, p) == .pause && heard(.asking, p) != .yes && Talk.order(p) == .pause, "\(w.code): \(p)") }
            for r in w.resume { #expect(heard(.working, r) == .resume && Talk.order(r) == .resume, "\(w.code): \(r)") }
            for e in w.end { #expect(heard(.idle, e) == .end, "\(w.code): \(e)") }
            for q in w.quiet { #expect(heard(.speaking, q) == .quiet, "\(w.code): \(q)") }
            for n in w.noise { #expect(heard(.idle, n) == .ignore && heard(.asking, n) == .ignore, "\(w.code): \(n)") }
            for a in w.alone { #expect(isRequest(heard(.idle, a, sure: 0.3)), "\(w.code): \(a)") }
            // English still works, because people mix.
            #expect(heard(.asking, "yes") == .yes && heard(.asking, "no") == .no && heard(.working, "stop") == .stop && heard(.working, "carry on") == .resume && heard(.idle, "that's all") == .end)
        }
        // Someone who doesn't use that language: its yes approves nothing, its no and stop still hold back.
        Words.$ownCodes.withValue([]) {
            for y in w.yes where !Talk.yes.contains(Talk.key(y)) { #expect(heard(.asking, y) != .yes, "\(w.code): \(y)") }
            for n in w.no + w.stop { #expect(heard(.asking, n) == .no, "\(w.code): \(n)") }
        }
    }
}

@Test func aYesMustBeClearInEveryLanguage() {
    let vague = ["de": ["genau", "ja aber nicht jetzt", "ja ich glaube schon", "vielleicht", "ja oder nein", "das ist ja schön"], "es": ["sí pero no ahora", "si quieres", "quizás", "bueno", "creo que sí"], "fr": ["oui mais pas maintenant", "peut-être", "si tu veux", "c'est bon", "je crois que oui"],
                 "it": ["sì ma non ora", "forse", "credo di sì", "vai", "se vuoi"], "nl": ["ja maar niet nu", "misschien", "ik denk het wel", "ja of nee"], "pt": ["sim mas não agora", "talvez", "acho que sim", "isso", "tudo bem"],
                 "hi": ["जी", "हाँ लेकिन अभी नहीं", "शायद", "हम्म"], "ja": ["いいです", "いいよ", "大丈夫です", "うん", "たぶん", "はいでもあとで", "そうですね"], "ko": ["어", "괜찮아요", "아마도", "네 근데 나중에", "글쎄요"], "zh": ["嗯", "也许", "好像是", "是吗", "可能吧", "好是好"]]
    for w in Words.all { Words.$ownCodes.withValue([w.code]) { for s in vague[w.code]! { #expect(heard(.asking, s) != .yes && Talk.answer(s) != true, "\(w.code): \(s)") } } }
    // Polite words around a stop or a no don't matter.
    Words.$ownCodes.withValue(["de", "ja", "fr"]) {
        #expect(heard(.working, "Stopp, bitte") == .stop && heard(.working, "Bitte warte") == .pause && heard(.working, "止めてください") == .stop && heard(.working, "Arrête, s’il te plaît") == .stop)
        #expect(heard(.asking, "結構です") == .no && heard(.asking, "Ja, bitte.") == .yes && heard(.asking, "Oui, vas-y !") == .yes)
    }
}

@Test func aMisheardStopStillStopsInEveryLanguage() {
    for (code, words) in ["es": ["pera", "parar", "salto"], "fr": ["arrêté", "arrêter"], "it": ["forma", "fermi"], "pt": ["parem", "chegar"], "de": ["Stoppt", "halte"]] {
        Words.$ownCodes.withValue([code]) { for w in words { #expect(heard(.working, w, sure: 0.3) == .stop && heard(.asking, w, sure: 0.3) == .no, "\(code): \(w)") } }
        // Not in English, where "forma" and "pera" are nothing special.
        Words.$ownCodes.withValue([]) { #expect(!Talk.soundsLikeStop("pera") && !Talk.soundsLikeStop("forma") && !Talk.soundsLikeStop("yes")) }
    }
    Words.$ownCodes.withValue(["es"]) { #expect(heard(.working, "usa la forma azul") == .steer("usa la forma azul") && heard(.idle, "baja") == .request("baja")) }
    #expect(Talk.oneLetterApart("para", "para") && Talk.oneLetterApart("para", "parar") && Talk.oneLetterApart("stopp", "stop") && !Talk.oneLetterApart("para", "nada") && !Talk.oneLetterApart("ferma", "firme"))
}

@Test func itsOwnVoiceIsKnownInEveryLanguage() {
    let ja = "送信ボタンを押しました。ほかに何かありますか？"
    #expect(Talk.isEcho("送信ボタンを押しました", of: ja) && Talk.isEcho("ボタンを押しましたほかに", of: ja) && !Talk.isEcho("計算機を開いて", of: ja))
    #expect(Talk.isEcho("보내기를 눌렀어요", of: "보내기를 눌렀어요. 더 필요한 게 있나요?") && !Talk.isEcho("계산기 열어줘", of: "보내기를 눌렀어요."))
    #expect(Talk.isEcho("已按下发送", of: "已按下发送。还需要什么？") && !Talk.isEcho("打开计算器", of: "已按下发送。"))
    Words.$ownCodes.withValue(["ja", "de", "zh"]) {
        // "Stop" at the end of LordMouse's own words counts, unless LordMouse says that word.
        #expect(Talk.halts("送信ボタンを押しました止めて", over: ja) && !Talk.halts("音楽を止めて", over: "音楽を止めて再生します"))
        #expect(Talk.halts("Ich habe auf Senden gedrückt stopp", over: "Ich habe auf Senden gedrückt.") && Talk.halts("已按下发送停", over: "已按下发送。"))
        #expect(!Talk.halts("die Musik nicht stoppen"))
    }
    // One word can be the whole answer when LordMouse has just asked.
    Words.$ownCodes.withValue(["ja"]) {
        #expect(heard(.idle, "仕事用", sure: 0.4, question: "仕事用と個人用、どちらのプロファイルを使いますか？") == .request("仕事用") && heard(.idle, "はい", sure: 0.4, question: "続けますか？") == .request("はい"))
    }
    #expect(Talk.mustHear.count >= 9)
}
