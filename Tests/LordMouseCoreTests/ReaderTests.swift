import Foundation
import Testing
@testable import LordMouseCore

@Test func shortListsAreReadWhole() {
    #expect(Screen.Reader.pick(20, shown: [3, 4], ends: 3) == Array(0..<20))
    #expect(Screen.Reader.pick(Screen.Reader.mostRows, shown: [], ends: 3).count == Screen.Reader.mostRows)
}

@Test func longListsAreReadInViewAndAtTheEnds() {
    #expect(Screen.Reader.pick(1000, shown: [400, 401, 402], ends: 3) == [0, 1, 2, 400, 401, 402, 997, 998, 999])
    #expect(Screen.Reader.pick(1000, shown: [1, 2, 3], ends: 3) == [0, 1, 2, 3, 997, 998, 999])          // nothing twice, in order
    #expect(Screen.Reader.pick(1000, shown: [400], ends: 0) == [400])
}

@Test func readingStopsAtItsLimitsAndSaysSo() {
    let r = Screen.Reader(seconds: 60)
    #expect(r.goesOn(0, 10, waiting: true) && !r.goesOn(10, 10, waiting: false) && !r.left.early)        // read to the end: nothing left out
    #expect(!r.goesOn(10, 10, waiting: true) && r.left.early)
    let late = Screen.Reader(seconds: -1)
    #expect(!late.goesOn(0, 10, waiting: true) && late.left.early)
}

@Test func whatWasLeftOutIsSaid() {
    let none = Screen.Left(), rows = Screen.Left(rows: 984, of: 1000), early = Screen.Left(early: true)
    #expect(none.isNothing && none.whenNotFound == nil && none.afterAnswer == nil && none.forAI.isEmpty)
    let part = "16 of \(1000.formatted()) rows"
    #expect([rows.whenNotFound?.english ?? "", rows.afterAnswer?.english ?? "", rows.forAI].allSatisfy { $0.contains(part) })
    var looked = rows
    looked.searched = 484
    #expect(looked.whenNotFound?.english.contains("500 of \(1000.formatted()) rows") == true)
    #expect(looked.mayHide)
    looked.searched = 984          // every row's name was checked, so there's nothing left to warn about
    #expect(looked.whenNotFound?.english.contains("may be") == false && !looked.mayHide)
    #expect(early.mayHide && !none.mayHide)
    #expect(rows.forAI.contains("Never say that something isn't in the list"))
    #expect(early.whenNotFound != nil && early.afterAnswer != nil && !early.forAI.isEmpty)
}

@Test func notFoundInALongListSaysItWasntAllRead() async {
    let e = Engine(), send = [Control(role: "Button", label: "Send")]
    e.canHandOver = true
    let all = await e.perform("press Person 900", pid: -1, controls: send).0.english
    let some = await e.perform("press Person 900", pid: -1, controls: send, left: .init(rows: 984, of: 1000)).0.english
    #expect(!all.contains("rows") && some.hasPrefix(all) && some.contains("16 of \(1000.formatted()) rows"))
}

@Test func onlyWhatMayBeANameIsLookedUpFurtherDown() {
    #expect(["press Person 900", "open the Zurich invoice", "Zurich invoice", "select Person 900"].allSatisfy(Language.mayBeAName))
    #expect(["make it bold", "reply saying thanks", "delete this email", "turn it down", "put this in the middle", "order a pizza", "show unread messages"].allSatisfy { !Language.mayBeAName($0) })
    let named = ["de": "öffne die Rechnung Zürich", "es": "abre la factura de Zúrich", "fr": "ouvre la facture de Zurich", "it": "apri la fattura di Zurigo", "nl": "open de factuur van Zürich",
                 "pt": "abra a fatura de Zurique", "hi": "ज़्यूरिख बिल खोलो", "ja": "チューリッヒの請求書を開いて", "ko": "취리히 청구서 열어 줘", "zh": "打开苏黎世发票"]
    let vague = ["de": "lösche diese E-Mail", "es": "borra este correo", "fr": "supprime ce message", "it": "elimina questa email", "nl": "verwijder deze e-mail",
                 "pt": "apague este e-mail", "hi": "यह ईमेल हटाओ", "ja": "このメールを削除して", "ko": "이 메일 삭제해 줘", "zh": "删除这封邮件"]
    for (l, s) in named { Words.$ownCodes.withValue([l]) { #expect(Language.mayBeAName(s), "\(s)") } }
    for (l, s) in vague { Words.$ownCodes.withValue([l]) { #expect(!Language.mayBeAName(s), "\(s)") } }
}

@Test func aSecondSentenceFollowsWithTheRightSpace() {
    #expect(Said(verbatim: "Not here.").then(Said(verbatim: "Scroll.")).text == "Not here. Scroll." && Said(verbatim: "ありません。").then(Said(verbatim: "続き。")).text == "ありません。続き。")
    #expect(Said(verbatim: "Not here.").then(nil).english == "Not here.")
}

@Test func aGuessIsAskedAboutBeforeItIsPressed() async {
    let e = Engine(), box = Control(role: "Button", label: "Mailbox 9")
    e.dryRun = true
    e.confirm = { _ in false }
    let sure = await e.act(box, step: "press Person 900", pid: -1, how: "").0, guess = await e.act(box, step: "press Person 900", pid: -1, how: "", guess: true).0
    #expect(sure.ok && !guess.ok)
}

/// Choosing another row has to count as a change, or a press that worked is reported as one that did nothing.
@Test func anotherRowChosenIsAChange() {
    let rows = Array(100..<1100)
    func places(_ picked: [Int]) -> [Int] { Screen.Reader.places(picked, in: rows) { $0 - 100 } }
    #expect(places([103]) == places([103]))
    #expect(places([103]) != places([104]) && places([103]) != places([]) && places([103]) != places([103, 104]))
    #expect(places([]).isEmpty)
    // "Select all" in a long list stays quick to compare, and one row more or less still shows.
    #expect(places(rows).count == 22 && places(rows) != places(Array(rows.dropLast())))
    // A list that can't say a row's number: its place among the rows is used instead.
    #expect(Screen.Reader.places([103], in: rows) { _ in nil } == [1, 3, 3])
}

/// "New email" that finds "New Message" is answered at once, without a search through every row for something called "new email".
@Test func aPickWithAWordOfTheRequestNeedsNoSearch() {
    for (name, ask) in [("New Message", "new email"), ("View > Sort By > Unread", "sort by unread"), ("Neue E-Mail", "neue Mail"), ("Nouveau message", "nouveau mail"), ("新規メール", "新しいメール"), ("新邮件", "写邮件"), ("새로운 메시지", "새로운 메일")] {
        #expect(Language.sharesAWord(name, ask), "\(name): \(ask)")
    }
    for (name, ask) in [("Mailbox 9", "Person 900"), ("Archive", "Zurich invoice"), ("受信", "請求書 田中")] { #expect(!Language.sharesAWord(name, ask), "\(name): \(ask)") }
}
