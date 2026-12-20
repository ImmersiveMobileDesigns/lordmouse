import Testing
import Foundation
@testable import LordMouseCore

private let languages = ["de", "es", "fr", "hi", "it", "ja", "ko", "nl", "pt-BR", "zh-Hans"]
/// The app's translations, by English text and language.
private let catalog: [String: [String: String]] = {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/Localizable.xcstrings").standardizedFileURL
    let all = (try? JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])?["strings"] as? [String: [String: Any]] ?? [:]
    return all.mapValues { s in (s["localizations"] as? [String: [String: Any]] ?? [:]).compactMapValues { ($0["stringUnit"] as? [String: String])?["value"] } }
}()
/// What stands between quotation marks, in the way any of the languages writes them.
private func quoted(_ s: String) -> [String] {
    let r = try! NSRegularExpression(pattern: "“([^”]+)”|„([^“]+)“|«\\s*([^»]+?)\\s*»|「([^」]+)」|‘([^’]+)’")
    return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { m in (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: s) }.first.map { String(s[$0]) } }
}

@Test func saysItToThePersonAndInEnglish() {
    // Without the app's translations both are English.
    let o = Outcome.worked("Pressed \("Senden")")
    #expect(o.message == "Pressed Senden" && o.english == "Pressed Senden" && o.ok && !o.wasStopped)
    // Words inside other words follow along: each is put together in its own language.
    let two = Said(name: Said.inEnglish ? "the text box" : "Textfeld")
    #expect(two.text == "Textfeld" && two.english == "the text box")
    let m = Said("Typing in \(two.words)…")
    #expect(m.text == "Typing in Textfeld…" && m.english == "Typing in the text box…")
    #expect(Outcome.stopped.wasStopped && Outcome.failed("Cancelled. Nothing was pressed.").wasStopped && !Outcome.failed("Send is gone.").wasStopped)
    #expect(Outcome.here("Send").onlyShown && !Outcome.worked("Pressed \("Send")").onlyShown)
    // What an AI wrote is passed on as it is, percent signs and all.
    #expect(Outcome.answer("50 % von „%@“").message == "50 % von „%@“")
    // A box or button without a name.
    #expect(Control(role: "TextField", label: Screen.textBox).named == "the text box" && Control(role: "Button", label: Screen.noName + " by Total").named == "(no name) by Total")
}

/// A request after the wake phrase: "%@, stop", "%@、ストップ" or "%@，停". Its comma is the language's own.
private func afterWakePhrase(_ s: String) -> String { s.replacingOccurrences(of: "^%@[,、，] ?", with: "", options: .regularExpression) }

/// Someone who reads the button says its word.
@Test func theStopButtonsWordStopsItInEveryLanguage() {
    let words = catalog["Stop"] ?? [:]
    #expect(words.count == languages.count)
    for (l, w) in words { #expect(Talk.order(w) == .stop && Talk.answer(w) == false, "\(l): \(w)") }
}

/// What it asks out loud in a conversation. The microphone may hear it, in part as well, and no part of it may answer the question or stop a task.
@Test func whatItAsksOutLoudHoldsNoAnswer() {
    for key in ["Was that for me?", "Is that what you want instead?", "Please say that again."] {
        let words = catalog[key] ?? [:]
        #expect(words.count == languages.count, "\(key)")
        for (l, said) in [("en", key)] + words.map({ ($0.key, $0.value) }) {
            // No spaces in Japanese and Chinese, so any piece of them can be heard.
            let joined = l == "ja" || l == "zh-Hans", parts = joined ? said.map(String.init) : said.split(separator: " ").map(String.init)
            Words.$ownCodes.withValue([String(l.prefix(2))]) {
                for i in parts.indices { for j in i..<parts.count {
                    let part = parts[i...j].joined(separator: joined ? "" : " ")
                    var m = Talk.Aside(); m.sure = 0.9
                    #expect(Talk.isMine(part, about: "the blue one", .asks, m) == .nothing, "\(l): \(part)")
                    #expect(!Talk.halts(part) && Talk.answerOver(part, over: said, near: said) == nil, "\(l): \(part)")
                } }
            }
        }
    }
}

/// Every translation puts in the same things as the English, so none can crash or show a stray "%@".
@Test func translationsHaveTheSamePlaces() {
    #expect(catalog.count > 800)
    func places(_ s: String) -> [String] {
        let r = try! NSRegularExpression(pattern: "%(?:(\\d+)\\$)?(@|lld)")
        return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).enumerated().map { i, m in
            "\(Range(m.range(at: 1), in: s).flatMap { Int(s[$0]) } ?? i + 1)" + s[Range(m.range(at: 2), in: s)!]
        }.sorted()
    }
    for (key, words) in catalog { for l in languages { if let w = words[l] { #expect(Set(places(w)) == Set(places(key)), "\(l): \(key) -> \(w)") } } }
}

/// The examples LordMouse gives are requests it understands, in the language it gives them in.
@Test(arguments: languages) func examplesWork(_ l: String) {
    func example(_ key: String, _ n: Int = 0, _ fits: (String) -> Bool) {
        guard let words = catalog[key]?[l] else { Issue.record("\(l): no \(key)"); return }
        let q = quoted(words)
        #expect(q.count > n && fits(q[n]), "\(l): \(words) -> \(q)")
    }
    let button = ["de": "Senden", "es": "Enviar", "fr": "Envoyer", "hi": "भेजें", "it": "Invia", "ja": "送信", "ko": "보내기", "nl": "Verstuur", "pt-BR": "Enviar", "zh-Hans": "发送"][l]!
    func presses(_ s: String) -> Bool { Language.instant(s) == nil && Language.exact(s, in: [Control(role: "Button", label: "Other"), Control(role: "Button", label: button)])?.label == button }
    Words.$ownCodes.withValue([String(l.prefix(2))]) {
        example("Numbered %lld things. Say or type a number, like “number 3”.") { Language.instant($0) == .number(3) }
        example("Say “show numbers” first, then pick one.") { Language.instant($0) == .showNumbers }
        example("I can only follow exact words right now. Use the exact name of a button or menu, like “press Send”. %@", 0, presses)
        example("I can't answer questions without an AI. You can still ask for things by their exact name, like “press Send”. %@", 0, presses)
        example("Which box? Say “type … into %@”, for example.") { Language.instant($0.replacingOccurrences(of: "…", with: "Tokio").replacingOccurrences(of: "%@", with: "Mail")) == .type(text: "Tokio", field: "Mail") }
        example("Paused. Say “carry on” when ready.") { Talk.order($0) == .resume }
        example("Pause until I say carry on") { Talk.order($0) == .resume }
        let pause = "Or press Pause, or hold the shortcut and say “wait”. Say “carry on” to go again."
        let from = quoted(catalog[pause]?[l] ?? "").count - 2      // the name of the Pause button is in quotes too in some
        example(pause, from) { Talk.order($0) == .pause }
        example(pause, from + 1) { Talk.order($0) == .resume }
        func ends(_ s: String) -> Bool { Talk.route(.idle, s, speaking: "", own: false, sure: 1) == .end }
        example("Say what to do. Talk any time to change it. Say “that’s all” or tap %@ to end.", 0, ends)
        example("Was that for me? Say “%@, yes”.") { Talk.answer(afterWakePhrase($0)) == true }
        example("Muted %@. Say “unmute the song” to hear it again.") { Media.asked($0) == .unmute }
        let talk = "Talk back and forth hands-free: pause when you’re done, LordMouse answers out loud, then listens again. Talk any time, also while it works: “stop” stops it. Say “that’s all” or press Esc to end."
        example(talk) { Talk.order($0) == .stop }
        example(talk, 1, ends)
        example("Say “%@, stop”, or what to change.") { Talk.order(afterWakePhrase($0)) == .stop }
        // Live voice: how to end it, what the menu calls it, and who keeps what for how long.
        let sign = "A sign stays on screen the whole time. Press End on it, press Esc or say “that’s all” to stop. It also ends by itself after a minute of silence."
        example(sign, quoted(catalog[sign]?[l] ?? "").count - 1, ends)
        example("Or choose “Start Live Voice” in the menu, from the app you want help with.") { $0 == catalog["Start Live Voice"]?[l] }
        #expect(catalog["LordMouse saves no sound and nothing that was said, only a list of the steps. %@ says it may keep what it receives for up to 30 days, to check for abuse."]?[l]?.contains("30") == true)
        example("Run one by saying or typing its name, like “run Morning setup”, from the LordMouse menu, by asking Siri “Run Morning setup in LordMouse”, or with a link such as lordmouse://run?workflow=Morning%20setup.") {
            Workflows.named($0, among: [Workflow(name: "Morning setup", steps: ["open Mail"])]) != nil
        }
        let memory = "Nothing yet. Say or type “remember that …”, or “in this app, remember that …”."
        for (n, here) in [(0, false), (1, true)] {
            example(memory, n) { if case .remember(let what, let only)? = Language.instant($0.replacingOccurrences(of: "…", with: "Tokio")) { return what == "Tokio" && only == here } else { return false } }
        }
        let without = "Without an AI, LordMouse still does exact requests like “press Send” or “open Safari”. For everything else, pick a cloud AI, or Ollama or LM Studio to keep it on this Mac."
        let exact = "It works out what you mean. Without one, LordMouse follows exact words, like “press Send” or “open Safari”."
        // What can be opened before the permission, by its name in this language.
        let apps = Finder_.installed()
        func opens(_ name: String) -> (String) -> Bool { { s in if case .open(let t) = FirstTry.understand(s, apps: apps) { return t.name == name } else { return false } } }
        for k in [without, exact] { example(k, 0, presses); if apps["safari"] != nil { example(k, 1, opens("Safari")) } }
        if apps["notes"] != nil {
            for k in ["%@ didn’t open. Try “open Notes” instead.", "For now this opens apps, folders and websites, like “open Notes”. The next step lets LordMouse do the rest.", "Voice is on. Hold the keys and say “open Notes”.",
                      "LordMouse needs your permission to press buttons first. For now it can open apps, folders and websites, like “open Notes”."] { example(k, 0, opens("Notes")) }
        }
        if apps["notes"] != nil { example("It heard you. From now on, say “%@, open Notes”.") { opens("Notes")(afterWakePhrase($0)) } }
        let wake = catalog["Say “%@, open Safari”, or just “%@” to start a conversation. The microphone stays on while this is on, and macOS shows its orange dot. Until it hears its name, everything is checked on this Mac and never kept or sent."]?[l] ?? ""
        let greeted = Language.instant(afterWakePhrase(quoted(wake).first ?? ""))
        if case .open? = greeted {} else { Issue.record("\(l): \(wake)") }
        if apps["calculator"] != nil { example("I only caught “%@”. Say the whole request, like “open Calculator”.", 1, opens("Calculator")) }
        if apps["mail"] != nil { example("A workflow is a list of requests LordMouse does in order, like “open Mail”, then “show today’s unread messages”. Save one here or from History.", 0, opens("Mail")) }

        // What the bar and Setup offer to try.
        func offered(_ key: String) -> String { catalog[key]?[l] ?? "" }
        if apps["calculator"] != nil { let ok = opens("Calculator")(offered("open Calculator")); #expect(ok, "\(l): \(offered("open Calculator"))") }
        let folder = opens("Downloads")(offered("open Downloads")), site = opens("apple.com")(offered("open apple.com"))
        #expect(folder && site, "\(l): \(offered("open Downloads")), \(offered("open apple.com"))")
        #expect(Language.exact(offered("press 7"), in: [Control(role: "Button", label: "7"), Control(role: "Button", label: "8")])?.label == "7" && Language.instant(offered("show numbers")) == .showNumbers, "\(l)")
        for (key, menu) in Apple.menus { let m = menu[languages.firstIndex(of: l)!]; #expect(Language.instant(offered(key)) == nil && Language.exact(offered(key), in: [Control(role: "MenuItem", label: "Other"), Control(role: "MenuItem", label: m)])?.label == m, "\(l): \(offered(key)) is \(m)") }
        for k in ["7 times 6", "search for the weather tomorrow", "what’s this page about?", "reply saying thanks", "show unread messages", "turn on dark mode", "make the text bigger", "what can I do here?"] { #expect(!offered(k).isEmpty && Language.steps(offered(k)).count == 1, "\(l): \(k)") }
    }
}

/// What Apple's apps on macOS 27 call these, in the order of `languages`: Safari, Mail, Finder, Music and Notes.
private enum Apple {
    static let menus: [String: [String]] = [
        "new tab": ["Neuer Tab", "Nueva pestaña", "Nouvel onglet", "नया टैब", "Nuovo pannello", "新規タブ", "새로운 탭", "Nieuw tabblad", "Nova Aba", "新建标签页"],
        "new window": ["Neues Fenster", "Nueva ventana", "Nouvelle fenêtre", "नई विंडो", "Nuova finestra", "新規ウインドウ", "새로운 윈도우", "Nieuw venster", "Nova Janela", "新建窗口"],
        "new message": ["Neue E-Mail", "Nuevo mensaje", "Nouveau message", "नया संदेश", "Nuovo messaggio", "新規メッセージ", "새로운 메시지", "Nieuw bericht", "Nova Mensagem", "新建邮件"],
        "reply": ["Antworten", "Responder", "Répondre", "जवाब दें", "Rispondi", "返信", "답장", "Antwoord", "Responder", "回复"],
        "new folder": ["Neuer Ordner", "Nueva carpeta", "Nouveau dossier", "नया फ़ोल्डर", "Nuova cartella", "新規フォルダ", "새로운 폴더", "Nieuwe map", "Nova Pasta", "新建文件夹"],
        "play": ["Wiedergabe", "Reproducir", "Lecture", "चलाएँ", "Riproduci", "再生", "재생", "Speel af", "Reproduzir", "播放"],
        "new note": ["Neue Notiz", "Nueva nota", "Nouvelle note", "नया नोट", "Nuova nota", "新規メモ", "새로운 메모", "Nieuwe notitie", "Nova Nota", "新建备忘录"]]
}
