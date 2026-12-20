import Foundation
import Testing
@testable import LordMouseCore

/// Mail in each of the 11 languages, with Mail's own names, and three requests for the messages that were flagged or not read yet.
private struct Mail {
    let filter: String, unread: String, flagged: String, sort: String, flag: String, archive: String, inbox: String, sent: String
    let askUnread: String, askFlagged: String, askSent: String, flagThis: String, archiveThis: String, view: String
    var menus: [Control] { ["\(view) > \(filter) > \(unread)", "\(view) > \(filter) > \(flagged)", "\(view) > \(sort) > \(unread)"].map { Control(role: "MenuItem", label: $0) } }
    var window: [Control] {
        [Control(role: "Row", label: inbox), Control(role: "Cell", label: inbox + " #2"), Control(role: "Row", label: sent), Control(role: "Cell", label: sent + " #2"),
         Control(role: "CheckBox", label: filter), Control(role: "Button", label: flag), Control(role: "Button", label: archive), Control(role: "Row", label: "Dana Li, Quarterly budget, 9:41")]
    }
}
private let mails: [String: Mail] = [
    "en": Mail(filter: "Filter", unread: "Unread", flagged: "Flagged", sort: "Sort By", flag: "Flag", archive: "Archive", inbox: "Inbox", sent: "Sent", askUnread: "show unread messages", askFlagged: "show only flagged messages",
               askSent: "show me what I sent", flagThis: "flag this message", archiveThis: "put this in the archive", view: "View"),
    "de": Mail(filter: "Filter", unread: "Ungelesen", flagged: "Markiert", sort: "Sortieren nach", flag: "Markierung", archive: "Archivieren", inbox: "Eingang", sent: "Gesendet", askUnread: "zeige ungelesene Nachrichten",
               askFlagged: "zeig nur markierte E-Mails", askSent: "zeig die gesendeten Mails", flagThis: "markiere diese E-Mail", archiveThis: "leg die Mail ins Archiv", view: "Darstellung"),
    "es": Mail(filter: "Filtrar", unread: "No leído", flagged: "Con indicador", sort: "Ordenar por", flag: "Indicador", archive: "Archivar", inbox: "Entrada", sent: "Enviados", askUnread: "muestra los mensajes no leídos",
               askFlagged: "muestra solo los mensajes con indicador", askSent: "muéstrame los correos enviados", flagThis: "pon un indicador a este mensaje", archiveThis: "archiva este correo", view: "Visualización"),
    "fr": Mail(filter: "Filtrer", unread: "Non lu", flagged: "Avec drapeau", sort: "Trier par", flag: "Drapeau", archive: "Archiver", inbox: "Boîte de réception", sent: "Envoyés", askUnread: "affiche les messages non lus",
               askFlagged: "affiche seulement les messages marqués", askSent: "montre-moi les messages envoyés", flagThis: "mets un drapeau à ce message", archiveThis: "archive ce message", view: "Présentation"),
    "it": Mail(filter: "Filtra", unread: "Non letto", flagged: "Contrassegnati", sort: "Ordina per", flag: "Contrassegno", archive: "Archivia", inbox: "Entrata", sent: "Inviata", askUnread: "mostra i messaggi non letti",
               askFlagged: "mostra solo i messaggi contrassegnati", askSent: "fammi vedere la posta inviata", flagThis: "contrassegna questo messaggio", archiveThis: "archivia questo messaggio", view: "Vista"),
    "nl": Mail(filter: "Filter", unread: "Ongelezen", flagged: "Gemarkeerd", sort: "Sorteer op", flag: "Markeer", archive: "Archiveer", inbox: "Inkomend", sent: "Verstuurd", askUnread: "toon ongelezen berichten",
               askFlagged: "toon alleen gemarkeerde berichten", askSent: "laat de verstuurde berichten zien", flagThis: "markeer dit bericht", archiveThis: "archiveer deze mail", view: "Weergave"),
    "pt": Mail(filter: "Filtro", unread: "Não lidas", flagged: "Sinalizadas", sort: "Ordenar por", flag: "Sinalizar", archive: "Arquivar", inbox: "Entrada", sent: "Enviados", askUnread: "mostra as mensagens não lidas",
               askFlagged: "mostre só as mensagens sinalizadas", askSent: "mostre os emails enviados", flagThis: "sinalize esta mensagem", archiveThis: "arquive esta mensagem", view: "Visualizar"),
    "hi": Mail(filter: "फ़िल्टर करें", unread: "अपठित", flagged: "फ़्लैग किए गए", sort: "इसके अनुसार सॉर्ट करें", flag: "फ़्लैग", archive: "आर्काइव करें", inbox: "इनबॉक्स", sent: "भेजा गया", askUnread: "अपठित संदेश दिखाओ",
               askFlagged: "सिर्फ़ फ़्लैग किए गए ईमेल दिखाओ", askSent: "भेजा गया मेल दिखाओ", flagThis: "इस ईमेल को फ़्लैग करो", archiveThis: "इस ईमेल को आर्काइव करो", view: "दृश्य"),
    "ja": Mail(filter: "フィルタ", unread: "未開封", flagged: "フラグ付き", sort: "表示順序", flag: "フラグを付ける", archive: "アーカイブする", inbox: "受信", sent: "送信済み", askUnread: "未開封のメールだけ見せて",
               askFlagged: "フラグ付きのメールだけ表示して", askSent: "送信済みのメールを見せて", flagThis: "このメールにフラグを付けて", archiveThis: "このメールをアーカイブして", view: "表示"),
    "ko": Mail(filter: "필터", unread: "읽지 않음", flagged: "깃발 표시됨", sort: "다음으로 정렬", flag: "깃발", archive: "보관", inbox: "받은 편지함", sent: "보낸 편지함", askUnread: "읽지 않은 메시지 보여줘",
               askFlagged: "깃발 표시된 메일만 보여줘", askSent: "보낸 편지함 보여줘", flagThis: "이 메일에 깃발 표시해줘", archiveThis: "이 메일 보관해줘", view: "보기"),
    "zh": Mail(filter: "过滤", unread: "未读", flagged: "旗标", sort: "排序方式", flag: "旗标", archive: "归档邮件", inbox: "收件箱", sent: "已发送", askUnread: "显示未读邮件",
               askFlagged: "只显示有旗标的邮件", askSent: "看看已发送的邮件", flagThis: "给这封邮件加旗标", archiveThis: "把这封邮件归档", view: "显示"),
]

@Test func askingToSeeSomethingIsKnownInEveryLanguage() {
    #expect(mails.count == 11)
    for (code, m) in mails {
        for ask in [m.askUnread, m.askFlagged, m.askSent] { #expect(Language.asksToSee(ask), "\(code): \(ask)") }
        for ask in [m.flagThis, m.archiveThis] { #expect(!Language.asksToSee(ask), "\(code): \(ask)") }
    }
    for ask in ["list my drafts", "can you show the sidebar", "only unread", "let me see it as columns", "just the ones with a flag", "the ones I marked", "bring up what I flagged", "hide what I read", "which ones did I flag?", "what haven't I read yet", "Welche Nachrichten hab ich markiert?", "Quali messaggi ho segnato?", "Ressors-moi les messages marqués", "どれだっけ", "मैंने किन ईमेल पर फ़्लैग लगाया था?", "मैंने कौन-कौन से मेल फ़्लैग किए थे?", "읽지 않은 것만", "带旗子的那些邮件"] { #expect(Language.asksToSee(ask), "\(ask)") }
    for ask in ["add this to my list", "make it bigger so I can read it", "reply to this", "switch to the list view", "new email", "just archive it", "archive the ones from Bob", "지금 만들어 줘"] { #expect(!Language.asksToSee(ask), "\(ask)") }
}

/// "Show flagged messages" must never flag or archive one: those buttons are looked at last, and then asked about first.
@Test func aButtonThatDoesSomethingIsNoWayToSeeSomething() {
    for (code, m) in mails {
        let offered = m.window + Language.named(in: m.menus, for: m.askFlagged, beside: m.window), first = Language.showing(offered)
        #expect(!first.contains { $0.role == "Button" }, "\(code)")
        #expect(first.contains { $0.role == "CheckBox" } && first.contains(where: Language.isView), "\(code)")
        for name in [m.flag, m.archive] { for ask in [m.askFlagged, m.askUnread] {
            #expect(Language.asksFirst(Control(role: "Button", label: name), for: ask, in: m.window, menus: m.menus), "\(code): \(name) for \(ask)")
        } }
        // Asked to do it, they are pressed as before.
        #expect(!Language.asksFirst(Control(role: "Button", label: m.flag), for: m.flagThis, in: m.window, menus: m.menus), "\(code): \(m.flagThis)")
        #expect(!Language.asksFirst(Control(role: "Button", label: m.archive), for: m.archiveThis, in: m.window, menus: m.menus), "\(code): \(m.archiveThis)")
        // The filter itself is a way, also where it is a plain button.
        #expect(!Language.asksFirst(Control(role: "Button", label: m.filter), for: m.askFlagged, in: m.window, menus: m.menus), "\(code): \(m.filter)")
    }
}

@Test func buttonsThatSayTheyShowSomethingAreOfferedAtOnce() {
    let view = Control(role: "MenuItem", label: "View > Show Sidebar"), link = Control(role: "Link", label: "Accounts")
    let pin = Control(role: "Button", label: "Show PIN"), freeze = Control(role: "Button", label: "Freeze card")
    #expect(Language.showing([link, pin, freeze, view]).map(\.label) == ["Accounts", "Show PIN", "View > Show Sidebar"])
    #expect(!Language.asksFirst(pin, for: "show me the code of my card", in: [link, pin, freeze], menus: [view]))
    // Nothing but buttons, like in Calculator: then they aren't looked at last.
    #expect(Language.showing([freeze, view]).count == 2)
    // An app without a View menu works as before.
    #expect(!Language.asksFirst(freeze, for: "show my card", in: [link, freeze], menus: []))
}

/// A French "the ones I marked" once ended at "Mark All Messages as Read".
@Test func aCommandOutsideTheViewMenuIsNoWayToSeeSomethingEither() {
    let en = mails["en"]!, readAll = Control(role: "MenuItem", label: "Mailbox > Mark All Messages as Read"), all = en.menus + [readAll]
    #expect(!Language.showing(en.window + all).contains { $0.label == readAll.label } && !Language.showing(all).contains { $0.label == readAll.label })
    #expect(Language.asksFirst(readAll, for: "just the ones I marked", in: en.window, menus: all))
    #expect(!Language.asksFirst(readAll, for: "mark everything as read", in: en.window, menus: all))
    #expect(!Language.asksFirst(en.menus[0], for: "just the ones I marked", in: en.window, menus: all))
}

/// Without a word like "show", "the messages I flagged" sounds like the button that flags one. The filter is offered too, and the button asked about.
@Test func whatSoundsLikeAFilterAndAButtonIsAskedAbout() {
    for (code, m) in mails { #expect(Language.alike(m.flagged, m.flag), "\(code): \(m.flagged), \(m.flag)") }
    #expect(!Language.alike("Unread", "Reply") && !Language.alike("Archive", "Arrange") && !Language.alike("Flagged", "Forward"))
    let en = mails["en"]!, flag = Control(role: "Button", label: "Flag"), ask = "those messages I flagged"
    #expect(!Language.asksToSee(ask) && Language.named(in: en.menus, for: ask, beside: en.window).map(\.leaf) == ["Flagged"])
    #expect(Language.asksFirst(flag, for: ask, in: en.window, menus: en.menus))
    #expect(!Language.asksFirst(flag, for: "flag it", in: en.window, menus: en.menus))
    // Also when the request has another word for it. But not beside a command that is named: "sort by unread".
    #expect(Language.asksFirst(flag, for: "those messages I marked", in: en.window, menus: en.menus))
    #expect(Language.named(in: en.menus, for: "sort by unread", beside: en.window).map(\.label) == ["View > Sort By > Unread"])
    #expect(!Language.meansThisOne("tout ce que j'ai marqué") && Language.meansThisOne("marque ce message"))
    // Only a filter raises the question. "View > Zoom > Zoom In" does the same as the button.
    #expect(!Language.asksFirst(Control(role: "Button", label: "Zoom in"), for: "zoom in a bit", in: [Control(role: "Button", label: "Zoom in")], menus: [Control(role: "MenuItem", label: "View > Zoom > Zoom In")]))
}

@Test func openingARowByItsNameNeedsNoModel() {
    for ask in ["open the email from Dana Li", "öffne die Mail von Dana Li", "abre el correo de Dana Li", "ouvre le mail de Dana Li", "apri la mail di Dana Li", "打开Dana Li发来的邮件"] {
        #expect(Language.asksToOpen(ask), "\(ask)")
        #expect(Language.pointed(at: mails["en"]!.window, in: ask, whole: true).map(\.label) == ["Dana Li, Quarterly budget, 9:41"], "\(ask)")
    }
    // A part of a name isn't enough to open something.
    #expect(Language.pointed(at: mails["en"]!.window, in: "open the budget", whole: true).isEmpty && Language.pointed(at: mails["en"]!.window, in: "open Dana's email", whole: true).isEmpty)
    #expect(!Language.asksToOpen("reply to Dana Li"))
}

/// "Zeige ungelesene Nachrichten" in an English Mail shares no word with it, so the model has to get the whole View menu, however long the mailbox is.
@Test func askingInAnotherLanguageThanTheAppGetsTheViewMenu() {
    let rows = (1...300).map { Control(role: "Row", label: "Person \($0), Subject \($0), 9:41") }
    for (app, m) in mails { for (spoken, other) in mails {
        for ask in [other.askUnread, other.askFlagged] {
            let window = m.window + rows, offered = Language.showing(window + Language.named(in: m.menus, for: ask, beside: window)), list = Language.keepingViews(offered, for: ask, limit: 60)
            #expect(list.count <= 60 && list.contains { $0.label == "\(m.view) > \(m.filter) > \(m.unread)" } && list.contains { $0.label == "\(m.view) > \(m.filter) > \(m.flagged)" }, "\(spoken) in \(app)")
        }
    } }
}

/// Japanese people say 未読, and Mail calls it 未開封: not the same word, so the model gets the filter and not the sorting that is called the same.
@Test func sortingIsNoWayToSeeSomething() {
    for (code, m) in mails {
        #expect(Language.sorts(m.menus[2]) && !Language.sorts(m.menus[0]), "\(code): \(m.sort)")
        #expect(!Language.named(in: m.menus, for: m.askUnread, beside: m.window).contains(where: Language.sorts), "\(code)")
    }
    let ja = mails["ja"]!, en = mails["en"]!
    #expect(Language.named(in: ja.menus, for: "未読メッセージを表示して", beside: ja.window).map(\.leaf) == ["未開封", "フラグ付き"])
    #expect(Language.named(in: en.menus, for: "show it sorted by unread", beside: en.window).contains(where: Language.sorts))
    // Swift counts two characters in "फ्लैग", so it was too short to be a name.
    #expect(Language.names("फ़्लैग किए गए", in: "सिर्फ़ फ़्लैग किए गए ईमेल दिखाओ"))
}

/// One thing is named, so no model is needed to find it.
@Test func whatARequestNamesIsFoundWithoutAModel() {
    func found(_ m: Mail, _ ask: String) -> [String] { Language.pointed(at: m.window + Language.named(in: m.menus, for: ask, beside: m.window), in: ask).map(\.label) }
    for (code, m) in mails {
        #expect(found(m, m.askUnread) == ["\(m.view) > \(m.filter) > \(m.unread)"], "\(code)")
        #expect(found(m, m.askSent) == [m.sent], "\(code)")
        if code != "fr" { #expect(found(m, m.askFlagged) == ["\(m.view) > \(m.filter) > \(m.flagged)"], "\(code)") }   // "marqués" isn't Mail's word
    }
    let en = mails["en"]!
    #expect(found(en, "show me Dana's email") == ["Dana Li, Quarterly budget, 9:41"])
    // Words that are in many names, and links inside an email, are no answer.
    let clutter = [Control(role: "Link", label: "Take the survey"), Control(role: "Link", label: "Unread messages"), Control(role: "Row", label: "The Daily, All that you marked, 7:02")]
    func amid(_ ask: String) -> [String] { Language.pointed(at: en.window + clutter + Language.named(in: en.menus, for: ask, beside: en.window), in: ask).map(\.label) }
    #expect(amid("show the ones I marked").isEmpty && amid("show me all that I marked").isEmpty)
    #expect(amid("show unread messages") == ["View > Filter > Unread"])
    #expect(Language.isNamed(en.window[7], in: "show me Dana's email") && Language.isNamed(en.window[7], in: "show me the email from dana li"))
    #expect(!Language.isNamed(Control(role: "Row", label: "Design team, 4 new messages"), in: "see what the designers said"))      // likely, but the model decides
    #expect(!Language.mayBeAName("the ones I marked") && Language.mayBeAName("Zurich invoice"))
    #expect(found(mails["ja"]!, "Dana Liのメールを見せて") == ["Dana Li, Quarterly budget, 9:41"])
    #expect(found(en, "show me the email from Sarah Khan").isEmpty)
    #expect(Language.pointed(at: [Control(role: "Row", label: "Me"), Control(role: "Text", label: "Messages")], in: "show me my messages").isEmpty)      // too short, and only a heading
}

/// "Only", "just" and "see" are in commands too. "Only flag this one" once opened the filter instead of flagging anything.
@Test func aCommandWithAWordForSeeingIsStillACommand() {
    let en = mails["en"]!, buttons = ["Reply", "Reply All", "Underline"].map { Control(role: "Button", label: $0) }
    for ask in ["archive only this message", "only flag this one", "flag it so I can see it later", "archive this, I don't want to see it", "I never want to see mail like this", "attach a file so they can see it",
                "reply only to the sender", "add a comment so Sam can see what I mean", "make this visible only to me", "print only this page",
                "archiviere nur diese Nachricht", "antworte nur dem Absender", "archiva solo este mensaje", "archive seulement ce message", "archivia solo questo messaggio", "archiveer alleen dit bericht",
                "arquive só esta mensagem", "このメッセージだけアーカイブして", "이 메시지만 보관해 줘", "只归档这封邮件", "सिर्फ इस मैसेज को आर्काइव करो"] {
        #expect(!Language.asksToSee(ask), "\(ask)")
        #expect(!Language.asksFirst(Control(role: "Button", label: "Archive"), for: ask, in: en.window, menus: en.menus), "\(ask)")
        #expect(!Language.named(in: en.menus, for: ask, beside: en.window + buttons).contains { $0.leaf == "Flagged" }, "\(ask)")
    }
    #expect(!Language.asksToSee("underline only the title", beside: buttons))
    // Said the other way round, it is about seeing.
    for ask in ["let me see it bigger", "show me this", "show only what I archived", "only the ones from this week", "just the flagged ones", "nur markierte", "solo archivados", "diese Nachricht anzeigen", "このメッセージを表示して", "इसे दिखाओ", "这周的邮件，只看未读"] {
        #expect(Language.asksToSee(ask), "\(ask)")
    }
    // "Comments > Show" has the word, but isn't what is asked for.
    let views = ["View > Show Ruler", "View > Comments > Show"].map { Control(role: "MenuItem", label: $0) }
    #expect(Language.pointed(at: views, in: "show the ruler").map(\.label) == ["View > Show Ruler"])
}
