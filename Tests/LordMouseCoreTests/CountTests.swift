import Foundation
import Testing
@testable import LordMouseCore

/// In each of the 11 languages: the count a mail app shows beside a mailbox, short and in full.
private let unread = [
    "en": ["263 unread", "1,297 unread messages"], "de": ["263 ungelesen", "1.297 ungelesene E-Mails"], "es": ["263 no leídos", "1.297 mensajes no leídos"],
    "fr": ["263 non lus", "1\u{202F}297\u{A0}messages non lus", "Non lus : 263"], "it": ["263 non letti", "1.297 messaggi non letti"], "nl": ["263 ongelezen", "1.297 ongelezen berichten"],
    "pt": ["263 não lidas", "1.297 mensagens por ler"], "hi": ["263 अपठित", "२६३ अपठित संदेश", "1,23,456 अपठित संदेश"], "ja": ["263件の未開封メッセージ", "未読263件", "未読 263"],
    "ko": ["263개의 읽지 않은 메시지", "읽지 않음 263개"], "zh": ["263封未读邮件", "未讀 263", "263 封未读"],
]

@Test func aNumberOfSomethingIsACountInEveryLanguage() {
    #expect(unread.count == 11)
    for (code, labels) in unread { for l in labels { #expect(Language.isCount(l), "\(code): \(l)") } }
    for l in ["263", "99+", "Unread (12)", "3 new", "5 items #2"] { #expect(Language.isCount(l), "\(l)") }
}

@Test func otherNamesWithNumbersAreNotCounts() {
    for l in ["Inbox", "Filter", "3D", "3D View", "1st", "Episode 12", "Track 3", "Version 2", "10:45", "10.45", "3 of 12", "$5", "5 €", "20%", "#4", "24/7", "", "iPhone 17",
              "Folge 12", "第12集", "제12화", "Reply to 3 people", "12 ways to cook rice at home today"] {
        #expect(!Language.isCount(l), "\(l)")
    }
}

private func row(_ name: String, _ y: Double, role: String = "Row") -> Control { Control(role: role, label: name, frame: CGRect(x: 0, y: y, width: 208, height: 19)) }
/// As Mail has it: at the end of the row, and a little taller than it.
private func badge(_ name: String, _ y: Double, role: String = "Button") -> Control { Control(role: role, label: name, frame: CGRect(x: 162, y: y - 1, width: 30, height: 20)) }

@Test func aCountBesideANameIsNoAnswer() {
    let asks = ["en": "show unread messages", "de": "zeige ungelesene Nachrichten", "es": "muestra los mensajes no leídos", "fr": "affiche les messages non lus", "it": "mostra i messaggi non letti",
                "nl": "toon ongelezen berichten", "pt": "mostra as mensagens não lidas", "hi": "अपठित संदेश दिखाओ", "ja": "未読メッセージを表示して", "ko": "읽지 않은 메시지 보여줘", "zh": "显示未读邮件"]
    let filter = Control(role: "CheckBox", label: "Filter", frame: CGRect(x: 500, y: 10, width: 30, height: 30))
    for (code, labels) in unread { for l in labels {
        #expect(Language.counts(in: [row("Inbox", 100), badge(l, 100), filter], for: asks[code]!).map(\.label) == [l], "\(code): \(l)")
    } }
}

@Test func aCountIsKeptWhereItMayBeTheAnswer() {
    func left(_ c: [Control], _ ask: String) -> [String] { Language.counts(in: c, for: ask).map(\.label) }
    // Its own number was asked for.
    #expect(left([row("Inbox", 100), badge("263 unread", 100)], "press the 263 one").isEmpty)
    #expect(left([row("Inbox", 100), badge("3 unread", 100)], "press the three").isEmpty)
    // On its own, not in a row: Calculator's keys, comments under a video. A link always leads somewhere.
    #expect(left([Control(role: "Button", label: "7", frame: CGRect(x: 0, y: 0, width: 40, height: 40))], "seven").isEmpty)
    #expect(left([row("Inbox", 100), badge("12 comments", 300)], "open the comments").isEmpty)
    #expect(left([row("A good story", 100), badge("12 comments", 100, role: "Link")], "open the comments").isEmpty)
    // The row is named after it: a day in a calendar, a song.
    #expect(left([row("14, 15, 16", 100), Control(role: "Cell", label: "15", frame: CGRect(x: 150, y: 100, width: 50, height: 19)), badge("15", 100)], "the middle of the month").isEmpty)
    #expect(left([row("7 Rings, Ariana Grande", 100), badge("7 Rings", 100)], "play something").isEmpty)
    #expect(left([row("Monday, December 14", 100, role: "Cell"), badge("14", 100)], "book a table for next Monday").isEmpty)
    #expect(left([row("Montag, 14. Dezember", 100, role: "Cell"), badge("14", 100)], "nächsten Montag").isEmpty)
    #expect(left([row("Inbox, 1,263 messages", 100), badge("263 unread", 100)], "show unread messages") == ["263 unread"])
    // The name itself always works.
    #expect(Language.exact("press 263 unread", in: [row("Inbox", 100), badge("263 unread", 100)])?.label == "263 unread")
}

/// Mail's own names for View > Filter > Unread, as someone would ask for it in each language.
@Test func aMenuCommandThatIsNamedIsOfferedToo() {
    for (leaf, ask) in [("Unread", "show unread messages"), ("Ungelesen", "zeige ungelesene Nachrichten"), ("No leído", "muestra los mensajes no leídos"), ("Non lu", "affiche les messages non lus"),
                        ("Non letto", "mostra i messaggi non letti"), ("Ongelezen", "toon ongelezen berichten"), ("Não lidas", "mostra as mensagens não lidas"), ("अपठित", "अपठित संदेश दिखाओ"),
                        ("未開封", "未開封のメールだけ見せて"), ("읽지 않음", "읽지 않은 메시지 보여줘"), ("未读", "显示未读邮件")] {
        #expect(Language.names(leaf, in: ask), "\(leaf): \(ask)")
        let menus = [Control(role: "MenuItem", label: "A > B > \(leaf)"), Control(role: "MenuItem", label: "A > B > Flagged")]
        #expect(Language.named(in: menus, for: ask, beside: [row("Inbox", 100)]).map(\.leaf) == [leaf])
    }
}

@Test func aNamedMenuSettlesWhichCommandIsMeant() {
    let both = ["View > Filter > Unread", "View > Sort By > Unread"].map { Control(role: "MenuItem", label: $0) }
    func offered(_ ask: String) -> [String] { Language.named(in: both, for: ask, beside: []).map(\.label) }
    #expect(offered("sort by unread") == ["View > Sort By > Unread"])
    #expect(offered("filter by unread") == ["View > Filter > Unread"])
    #expect(offered("show unread messages") == ["View > Filter > Unread"])      // sorting shows nothing else than before
}

@Test func onlyFittingMenuCommandsAreOffered() {
    func offered(_ item: Control, _ ask: String, beside: [Control] = []) -> Bool { !Language.named(in: [item], for: ask, beside: beside).isEmpty }
    let print = Control(role: "MenuItem", label: "File > Print…")
    #expect(offered(print, "print this email"))
    #expect(!offered(print, "print this email", beside: [Control(role: "Button", label: "Print")]))                 // the button is there already
    #expect(!offered(Control(role: "MenuItem", label: "Edit > Delete"), "delete this repository"))                  // hard to undo
    #expect(!offered(Control(role: "MenuItem", label: "File > Export as PDF…"), "export this"))                     // only a part of the name
    #expect(!offered(Control(role: "MenuItem", label: "View > As"), "switch it to a list"))                           // too little to go by
}

@Test func aGreyedOutCommandLeadsToWhatTurnsItOn() {
    let unread = Control(role: "MenuItem", label: "View > Filter > Unread", enabled: false)
    func way(_ item: Control, _ role: String = "CheckBox", _ label: String = "Filter", value: String = "0", enabled: Bool = true) -> String? {
        Language.wayTo(item, in: [Control(role: "Row", label: "Filter"), Control(role: role, label: label, value: value, enabled: enabled)])?.role
    }
    #expect(way(unread) == "CheckBox" && way(unread, "Button") == "Button")
    #expect(way(unread, value: "1") == nil)                                                          // on already: pressing it would turn it off
    #expect(way(unread, enabled: false) == nil && way(unread, "Button", "View") == nil && way(unread, "Button", "Unread") == nil)
    // Sorting has the same word in it, but the filter doesn't lead there.
    #expect(way(Control(role: "MenuItem", label: "View > Sort By > Unread", enabled: false)) == nil)
    #expect(way(Control(role: "MenuItem", label: "View > Filter > Unread")) == nil)                  // it works, so it is pressed itself
}

/// With no filter in the app, whatever else gets picked is a guess, and a guess is asked about first.
@Test func anUnrelatedPickBesideACountIsAGuess() {
    let count = badge("263 unread", 100), filter = Control(role: "MenuItem", label: "View > Filter > Unread")
    func strays(_ pick: String, _ ask: String = "show unread messages", named: [Control] = [], role: String = "Button") -> Bool {
        Language.strays(Control(role: role, label: pick), from: ask, counts: [count], named: named)
    }
    #expect(strays("Archive") && strays("Archive", named: [filter]))
    #expect(!strays("Filter", named: [filter]) && !strays("View > Filter > Unread", named: [filter], role: "MenuItem"))
    #expect(!strays("Unread only"))                         // it has the word itself
    #expect(strays("New Message"))                          // it has another word of the request, which the count hasn't
    #expect(!strays("Reply", "reply to the unread message") && !strays("New Message", "write a new message"))
    #expect(!strays("Archive", "archive this"))             // the count has nothing to do with it
}

/// The AI the person chose reads the whole list. It is told which buttons only count, still with their number, and never about one they asked for.
@Test func theAIHearsWhatIsOnlyACount() async {
    let mail = [row("Inbox", 100), badge("263 unread", 100), row("Junk", 120), badge("12 unread", 120), Control(role: "CheckBox", label: "Filter", frame: CGRect(x: 500, y: 10, width: 30, height: 30))]
    func list(_ ask: String, _ mail: [Control]) async -> [String] {
        let a = Agent(Cloud(.init(provider: .onDevice, model: "")))
        a.read = { _ in .init(controls: mail) }; a.offLimits = { _ in nil }
        nonisolated(unsafe) var told = ""
        a.think = { _, c in
            told = c.messages.flatMap { $0["content"] as? [[String: Any]] ?? [] }.compactMap { $0["text"] as? String }.joined(separator: "\n")
            return .init(calls: [.init(id: "1", name: "finish", input: ["message": "Done.", "success": true])])
        }
        _ = await a.run(ask, pid: -1)
        return told.components(separatedBy: "\n").filter { $0.hasPrefix("[") && !$0.contains(" Row ") && !$0.contains(" Cell ") }.map { $0.components(separatedBy: " @")[0] }
    }
    let both = ["[2] Button \"263 unread\" (only a count)", "[4] Button \"12 unread\" (only a count)", "[5] CheckBox \"Filter\""]
    #expect(await list("show unread messages", mail) == both)
    #expect(await list("how many unread messages are there?", mail) == both)
    #expect(await list("press the 263 one", mail) == ["[2] Button \"263 unread\"", both[1], both[2]])
    // A day in a date picker, where the person didn't say the number.
    let day = [row("Monday, December 14", 100, role: "Cell"), badge("14", 100)]
    #expect(await list("book a table for next Monday", day) == ["[2] Button \"14\""])
    #expect(Agent.rules.contains("(only a count)"))
}
