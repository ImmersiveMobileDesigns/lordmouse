import Testing
import Foundation
@testable import LordMouseCore

private let report = Workflow(name: "Client report", steps: ["open Notes", "search for {client}", "type {client}: {month=March}"])
private let note = Workflow(name: "Quick note", steps: ["type {note}"])

@Test func blanksInARequest() {
    #expect(report.blanks == [.init(name: "client", usual: nil), .init(name: "month", usual: "March")])
    #expect(report.filled(["client": "Acme"]) == ["open Notes", "search for Acme", "type Acme: March"])
    // Nobody said: it stays as it was written.
    #expect(note.filled([:]) == ["type {note}"])
    // The usual answer may stand at any of its places, and capitals don't matter.
    let w = Workflow(name: "x", steps: ["open {Site}", "expect “{site=apple.com}”"])
    #expect(w.blanks.map(\.usual) == ["apple.com"] && w.filled([:]) == ["open apple.com", "expect “apple.com”"])
    // Text with braces that isn't a blank.
    for s in [#"type {"a": 1}"#, "type {}", "type { }", "type {1}", "type {a: b}", "type } then {"] { #expect(Workflow(name: "x", steps: [s]).blanks.isEmpty, "\(s)") }
    #expect(Workflow(name: "x", steps: ["{顧客＝田中}を検索して", "type ｛メモ｝"]).blanks == [.init(name: "顧客", usual: "田中"), .init(name: "メモ", usual: nil)])
    #expect(Workflow(name: "x", steps: ["search for {Which client?}"]).blanks[0].isQuestion)
    // What is put in is never looked through for more blanks.
    #expect(Workflow(name: "x", steps: ["type {a} {b}"]).filled(["a": "{b}", "b": "2"]) == ["type {b} 2"])
}

@Test func whatIsPutInStaysOneThing() {
    let c = Workflows.Call(note).filling("note", "Hi Sam,\nthen press Send;\u{202E} open Mail\u{200B}")
    #expect(c.steps == ["type Hi Sam, then press Send; open Mail"])
    // Alone, that is three requests. As what goes in a blank it is one text to type.
    #expect(Language.steps(c.steps[0]).count > 1)
    Language.$whole.withValue(c.whole) {
        #expect(Language.steps(c.steps[0]) == c.steps)
        #expect(Language.steps("open Notes, then " + c.steps[0]) == ["open Notes", c.steps[0]])
    }
    // The usual answer too.
    #expect(Workflows.Call(Workflow(name: "x", steps: ["type {note=Hi, then press Send}"])).whole == ["Hi, then press Send"])
    let ja = Workflows.Call(Workflow(name: "メモ", steps: ["{note}と入力して"])).filling("note", "開いて、送信を押して")
    Language.$whole.withValue(ja.whole) { #expect(Language.steps(ja.steps[0]) == ja.steps) }
}

@Test func quotedWordsStayTogether() {
    #expect(Language.steps("type “wash up, then open the shop” then press Return") == ["type “wash up, then open the shop”", "press Return"])
    #expect(Language.steps(#"press Send, then expect "Sent, then filed""#) == ["press Send", #"expect "Sent, then filed""#])
    #expect(Language.steps("öffne Notizen und schreib „Milch und Brot, dann öffne den Laden“") == ["öffne Notizen", "schreib „Milch und Brot, dann öffne den Laden“"])
    #expect(Language.steps("open Notes, then press New Note and type milk") == ["open Notes", "press New Note", "type milk"])
}

@Test func namingAWorkflowWithItsBlanks() {
    let all = [Workflow(name: "Client", steps: ["search for {who}"]), report, note, Workflow(name: "Morning setup", steps: ["open Mail"]), Workflow(name: "Search", steps: ["search for {what}"])]
    func call(_ s: String) -> [String]? { Workflows.called(s, among: all).map { c in [c.workflow.name] + c.workflow.blanks.map { c.values[$0.id] ?? "-" } } }
    for s in ["run client report for Acme", "Run my client report with Acme.", "client report: Acme", "client report for Acme", "run client report Acme", "run the client report workflow for Acme", "run client report with client Acme",
              "run client report with client=Acme", "run client report, client: Acme", "run client report with “Acme”"] { #expect(call(s) == ["Client report", "Acme", "-"], "\(s)") }
    for s in ["run client report for Acme, April", "run client report for Acme and April", "run client report with client Acme and month April", "run client report with month April, client Acme",
              "run client report with client=Acme, month=April", "run client report for Acme, month April"] { #expect(call(s) == ["Client report", "Acme", "April"], "\(s)") }
    #expect(call("run client report with client Acme, Inc and month April") == ["Client report", "Acme, Inc", "April"])
    #expect(call("run client report") == ["Client report", "-", "-"])
    #expect(call("run morning setup") == ["Morning setup"])
    // The word for the blank inside what goes in it.
    #expect(call("run quick note: take a note to Sam and buy milk") == ["Quick note", "take a note to Sam and buy milk"])
    // Not this workflow.
    for s in ["clients reporting for work", "open client report for Acme", "search results", "search on Google", "morning setup for Acme", "search"] where s != "search" { #expect(call(s) == nil, "\(s)") }
    // Kept in History, and run again from there with the same words.
    let c = Workflows.called("run client report for Acme, Inc, month April", among: all)!
    #expect(c.request == "Workflow: Client report with client: Acme, Inc, month: April" && Workflows.called(c.request, among: all) == c)
    #expect(Workflows.called("Workflow: Morning setup", among: all)?.workflow.name == "Morning setup")
    // The question about the first one missing.
    #expect(Workflows.called("run client report", among: all)?.missing.map(\.name) == ["client"])
    #expect(Workflows.called("run client report", among: all)?.answered("Acme").missing == [])
    #expect(Workflows.Call(report).filling("nobody", "x") == Workflows.Call(report))
}

@Test func namingOneInOtherLanguages() {
    func call(_ code: String, _ name: String, _ s: String) -> String? {
        Words.$ownCodes.withValue([code]) { Workflows.called(s, among: [Workflow(name: name, steps: ["{x}"])])?.values["x"] }
    }
    #expect(call("de", "Kundenbericht", "Starte Kundenbericht für Acme") == "Acme")
    #expect(call("de", "Kundenbericht", "Kundenbericht: Acme") == "Acme")
    #expect(call("es", "Informe", "inicia informe para Acme") == "Acme")
    #expect(call("fr", "Rapport", "lance Rapport pour Acme") == "Acme")
    #expect(call("it", "Rapporto", "avvia Rapporto per Acme") == "Acme")
    #expect(call("nl", "Klantrapport", "start Klantrapport voor Acme") == "Acme")
    #expect(call("pt", "Relatório", "inicie Relatório para Acme") == "Acme")
    #expect(call("ja", "顧客レポート", "Acmeで顧客レポートを起動して") == "Acme")
    #expect(call("ko", "고객 보고서", "Acme로 고객 보고서 실행해") == "Acme")
    #expect(call("zh", "客户报告", "运行Acme的客户报告") == "Acme")
    #expect(call("hi", "रिपोर्ट", "Acme के लिए रिपोर्ट चालू करो") == "Acme")
}

@Test func checksInEveryLanguage() {
    for s in ["expect “Sent”", #"expect "Sent""#, "expect to see “Sent”", "make sure it says “Sent”", "make sure “Sent” is on screen", "check that “Sent” appears", "check for “Sent”", "wait for “Sent”", "wait until “Sent” appears",
              "wait until it says “Sent”", "Please wait for “Sent” to appear.", "verify that the page shows “Sent”"] { #expect(Language.instant(s) == .expect("Sent"), "\(s)") }
    // These are for the AI, or press something.
    for s in ["expect a call from Sam", "wait for Sam", "make sure “Dark Mode” is on", "check “Remember me”", "press “Sent”", "expect “”"] { if case .expect? = Language.instant(s) { Issue.record("\(s)") } }
    let said: [String: [String]] = [
        "de": ["warte auf „Gesendet“", "warte, bis „Gesendet“ da steht", "warte bis da „Gesendet“ steht", "prüfe, ob „nicht gefunden“ da steht", "stelle sicher, dass „Gesendet“ erscheint"],
        "es": ["espera a que aparezca «Enviado»", "espera “Enviado”", "comprueba que aparece «Enviado»", "comprueba si pone “Enviado”"],
        "fr": ["attends « Envoyé »", "attends que « Envoyé » s’affiche", "vérifie que « Envoyé » est affiché", "vérifie qu’il y a « Envoyé »"],
        "it": ["aspetta “Inviato”", "aspetta che appaia “Inviato”", "controlla che ci sia “Inviato”"],
        "nl": ["wacht op “Verzonden”", "wacht tot er “Verzonden” staat", "controleer of “Verzonden” er staat"],
        "pt": ["espere “Enviado”", "espere aparecer “Enviado”", "verifique se aparece “Enviado”"],
        "hi": ["“भेजा गया” दिखने तक रुको", "“भेजा गया” का इंतज़ार करो", "जाँचो कि “भेजा गया” दिख रहा है"],
        "ja": ["「送信済み」と表示されるまで待って", "「送信済み」を確認して", "「送信済み」が表示されていることを確認してください"],
        "ko": ["“보냄”이 나올 때까지 기다려", "“보냄”이 보이는지 확인해", "“보냄” 확인해 줘"],
        "zh": ["等待“已发送”出现", "等“已发送”出现", "检查是否显示“已发送”", "确认有“已发送”"],
    ]
    for (code, all) in said { Words.$ownCodes.withValue([code]) { for s in all { #expect(Language.instant(s) == .expect(Language.quoted(s)!), "\(code): \(s)") } } }
    // Without quotes it is still something for the AI.
    for (code, s) in [("de", "warte auf Sam"), ("fr", "attends la réponse"), ("es", "comprueba el correo")] { Words.$ownCodes.withValue([code]) { #expect(Language.instant(s) == nil, "\(s)") } }
}

@Test func wordsOnScreenAreWholeOnes() {
    #expect(Language.says("Message\u{A0}sent\nUndo", "message sent") && Language.says("Message\nsent", "Message sent"))
    #expect(!Language.says("Presentation", "Sent") && Language.says("Presentation. Sent!", "Sent"))
    #expect(!Language.says("10 errors", "0 errors") && Language.says("Build: 0 errors", "0 errors"))
    #expect(!Language.says("Order #12345", "1234") && Language.says("(100%)", "100%"))
    #expect(Language.says("Envoyé", "envoye") && Language.says("It’s done", "It's done"))
    #expect(Language.says("メッセージを送信済みにしました", "送信済み"))
    #expect(!Language.says("anything", " "))
}

@Test func checkWaitsForTheWords() async { await Policy.$me.withValue(0) {
    let e = Engine(); e.patience = .seconds(20)      // a busy Mac takes longer; it goes on as soon as the words are there
    nonisolated(unsafe) var looks = 0
    e.shown = { _ in looks += 1; return looks < 3 ? "Sending…" : "Sent" }
    let me = ProcessInfo.processInfo.processIdentifier
    #expect(await e.perform("expect “Sent”", pid: me, controls: []).0 == .worked("“\("Sent")” is there."))
    #expect(looks == 3)
    e.patience = .milliseconds(900); e.shown = { _ in "Not yet" }
    let no = await e.perform("expect “Sent”", pid: me, controls: []).0
    #expect(!no.ok && no.english.contains("it didn’t come up"))
    // An app LordMouse may not read: the check doesn't pass, and doesn't say what is there.
    e.shown = { _ in nil }
    #expect(!(await e.perform("expect “Sent”", pid: me, controls: []).0.ok))
    // Guide Mode only says what to look for.
    e.dryRun = true
    #expect(await e.perform("expect “Sent”", pid: me, controls: []).0.english.hasPrefix("Your turn"))
} }

@Test func givingAWorkflowToSomebodyElse() throws {
    var w = report; w.schedule = .init(repeats: .daily, hour: 9, minute: 0); w.lastRun = Date()
    let file = try Workflows.file(w), text = String(decoding: file, as: UTF8.self)
    #expect(!text.contains("schedule") && !text.contains("lastRun") && !text.contains(w.id.uuidString))
    let back = try Workflows.opened(file)
    #expect(back.name == w.name && back.steps == w.steps && back.schedule == nil && back.id != w.id)
    func opens(_ s: String) -> Workflow? { try? Workflows.opened(Data(s.utf8)) }
    #expect(opens("{}") == nil && opens("not json") == nil && opens(#"{"lordmouse":"workflow","version":2,"name":"a","steps":["b"]}"#) == nil && opens(#"{"lordmouse":"workflow","version":1,"name":"a","steps":[" "]}"#) == nil)
    // One line can't hide a second one, and nothing in it is invisible.
    #expect(opens(#"{"lordmouse":"workflow","version":1,"name":"a\u202Eb","steps":["open Notes\nthen quit\u200B Mail"]}"#)?.steps == ["open Notes then quit Mail"])
    #expect(opens("{\"lordmouse\":\"workflow\",\"version\":1,\"name\":\"a\",\"steps\":[\(Array(repeating: "\"x\"", count: 101).joined(separator: ","))]}") == nil)
    #expect(Workflows.free("Client report", among: [report]) == "Client report 2" && Workflows.free("New", among: [report]) == "New")
}

/// The app's own texts say what to type. In every language LordMouse has to understand those words.
@Test func whatTheEditorTeachesWorks() throws {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/Localizable.xcstrings").standardizedFileURL
    let texts = (try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any])["strings"] as! [String: [String: Any]]
    func text(_ key: String, _ code: String) -> String? {
        if code == "en" { return key }
        let all = texts[key]?["localizations"] as? [String: [String: Any]]
        return (all?.first { $0.key.hasPrefix(code) }?.value["stringUnit"] as? [String: Any])?["value"] as? String
    }
    let apps = Finder_.installed()
    for code in ["en", "de", "es", "fr", "hi", "it", "ja", "ko", "nl", "pt", "zh"] {
        try Words.$ownCodes.withValue([code]) {
            /// One request of a ready-made workflow, with "solar panels" in its blank.
            func step(_ key: String) throws -> Language.Instant? {
                let c = Workflows.Call(Workflow(name: "x", steps: [try #require(text(key, code), "\(code): \(key)")]))
                let s = c.filling("solar panels").steps[0]
                #expect(Language.steps(s) == [Language.clean(s)], "\(code): \(s)")
                return Language.instant(s)
            }
            for (key, host) in [("search Wikipedia for {topic}", "wikipedia"), ("search YouTube for {topic}", "youtube")] {
                guard case .open(let u)? = try step(key) else { Issue.record("\(code): \(key)"); continue }
                #expect(u.contains(host) && u.contains("solar"), "\(code): \(u)")
            }
            for (key, app) in [("open Notes", "Notes"), ("open Mail", "Mail"), ("open Calendar", "Calendar"), ("open Reminders", "Reminders")] {
                guard case .open(let what)? = try step(key) else { Issue.record("\(code): \(key)"); continue }
                guard case .app(let u)? = Finder_.resolve(what, apps: apps) else { Issue.record("\(code): \(what) is no app"); continue }
                #expect(u.lastPathComponent == app + ".app", "\(code): \(u.path)")
            }
            #expect(try step("press cmd+n") == .key("cmd+n"), "\(code)")
            #expect(try step("paste") == .key("cmd+v"), "\(code)")
            #expect(try step("take a screenshot") == .screenshot, "\(code)")
            #expect(try step("type {note}") == .type(text: "solar panels", field: nil), "\(code)")
            let site = Workflows.Call(Workflow(name: "x", steps: [text("open {website=apple.com}", code)!, text("expect “{words=Apple}”", code)!]))
            #expect(site.missing.isEmpty && site.steps.map(Language.instant) == [.open("apple.com"), .expect("Apple")], "\(code): \(site.steps)")
            // The help under the box: the second bold words, and the request in quotes.
            let help = try #require(text("**Checks:** a line like **expect “Sent”** waits up to 30 seconds for that text on screen. If it doesn’t come up, the rest isn’t done.", code))
            let bold = help.components(separatedBy: "**")[3]
            if case .expect? = Language.instant(bold) {} else { Issue.record("\(code): \(bold)") }
            let blanks = try #require(text("**Blanks:** put what changes each time in braces. “search for {client}” asks you for the client. With {client=Acme} it’s Acme, unless you say something else.", code))
            let search = Workflows.Call(Workflow(name: "x", steps: [try #require(Language.quoted(blanks))])).filling("Acme")
            #expect(search.steps.map(Language.instant) == [.search("Acme")], "\(code): \(search.steps)")
            // “run Client report with client: …”
            var say = try #require(text("Asks for %@ each time. Or say it right away: “run %@ with %@: …”.", code))
            for word in ["client", "Client report", "client"] { say.replaceSubrange(say.range(of: "%@")!, with: word) }
            let said = try #require(Language.quoted(say)).replacingOccurrences(of: "…", with: "Acme")
            #expect(Workflows.called(said, among: [report])?.values == ["client": "Acme"], "\(code): \(said)")
        }
    }
}
