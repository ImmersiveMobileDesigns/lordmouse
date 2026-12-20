import Foundation

/// Whether the person asks to go on with an unfinished task: "finish the last task", "weiter mit der letzten Aufgabe", "carry on".
extension Unfinished {
    /// How a language says "finish the last task": words that mean going on, words for the task, words that say it is one from before,
    /// words for what is left of it, and words that may stand between them. Everything said has to be one of these, so "finish the
    /// report" and "continue the video" stay requests of their own. So does "finish this task": that is one the person looks at.
    /// A word can be more than one of these, by a mark before it: "=" a task from before, "+" what is left of it.
    struct GoOn {
        let on: [String], what: [String], past: [String], left: [String], small: [String]
        static let going = 1, task = 2, before = 4, rest = 8
        /// Each word as `Words.plain` spells it, and what it is.
        var words: [(String, Int)] {
            func all(_ w: [String], _ kind: Int) -> [(String, Int)] {
                w.map { x in
                    if x.hasPrefix("=") { return (Words.plain(String(x.dropFirst())), Self.task | Self.before) }
                    if x.hasPrefix("+") { return (Words.plain(String(x.dropFirst())), Self.task | Self.rest) }
                    return (Words.plain(x), x.hasPrefix("do ") ? Self.going | Self.task | Self.rest : kind)
                }
            }
            return all(on, Self.going) + all(what, Self.task) + all(past, Self.before) + all(left, Self.rest) + all(small, 0)
        }
    }
    private static let goOn: [[(String, Int)]] = languages.map(\.words)

    public enum Asks: Sendable, Equatable {
        /// They name it as one from before: "finish the last task".
        case named
        /// No more than "carry on" or "do the rest", which can also be about what was just done, a song or a button.
        case bare
    }
    public static func asks(_ request: String) -> Asks? {
        let said = Words.plain(request)
        if said.isEmpty || said.count > 80 { return nil }
        func found(_ kinds: Int) -> Bool { goOn.contains { madeOf(said, $0, kinds) } }
        if found(GoOn.going | GoOn.task | GoOn.before) { return .named }
        if found(GoOn.going | GoOn.task | GoOn.rest) { return .bare }
        // A bare "go" or "go ahead" is a yes to something, not a request.
        return !["go", "go ahead"].contains(Language.norm(request)) && Talk.order(request) == .resume ? .bare : nil
    }
    /// Whether a text is nothing but these words, one after another, with all these kinds among them.
    private static func madeOf(_ said: String, _ words: [(String, Int)], _ kinds: Int) -> Bool {
        let end = RiskWords.isJoined(said) ? "" : " ", text = Array((said + end).utf8)
        let words = words.map { (Array(($0.0 + end).utf8), $0.1) }.filter { $0.0.count > end.utf8.count }
        // For every place in it that such words can fill it up to: which kinds they had, a bit for each of the sixteen.
        var to = [UInt16](repeating: 0, count: text.count + 1)
        to[0] = 1
        for i in text.indices where to[i] != 0 {
            for (w, kind) in words where i + w.count <= text.count && text[i..<(i + w.count)].elementsEqual(w) {
                for had in 0..<16 where to[i] & (1 << UInt16(had)) != 0 { to[i + w.count] |= 1 << UInt16(had | kind) }
            }
        }
        return (0..<16).contains { $0 & kinds == kinds && to[text.count] & (1 << UInt16($0)) != 0 }
    }

    private static let languages: [GoOn] = [
    .init(on: ["carry on", "continue", "go on", "resume", "finish", "complete", "keep going", "pick up", "pick it up", "get back to", "proceed", "do the rest", "do the remaining", "do what is left", "do whats left"],
        what: ["task", "tasks", "job", "request", "work", "thing", "one", "step", "steps", "+rest", "+what is left", "+whats left", "=where you left off", "=where we left off", "=where you stopped", "=where we stopped", "=where i stopped you", "=what you were doing", "=what we were doing", "=what you started"],
        past: ["last", "latest", "previous", "earlier", "unfinished", "interrupted", "incomplete", "old", "before", "yesterday"], left: ["remaining"],
        small: ["please", "ok", "okay", "now", "can", "could", "would", "will", "you", "lets", "let", "s", "us", "i", "want", "to", "with", "on", "of", "from", "doing", "working", "the", "my", "your", "our", "that", "it", "and", "just", "same", "was", "were", "for", "me", "again"]),
    .init(on: ["weiter", "weitermachen", "fort", "fortfahren", "fortsetzen", "beende", "beenden", "abschliessen", "erledige"], what: ["aufgabe", "auftrag", "arbeit", "+rest", "schritte", "schritten", "=aufgehort hast", "=aufgehort haben"],
        past: ["letzte", "letzten", "letzter", "vorige", "vorigen", "vorherige", "vorherigen", "unterbrochene", "unterbrochenen", "unfertige", "unfertigen", "offene", "offenen", "vorhin"], left: ["ubrige", "ubrigen", "restlichen"],
        small: ["bitte", "mach", "mache", "fahr", "fahre", "setz", "setze", "mit", "der", "die", "den", "dem", "das", "meine", "da", "dort", "wo", "du", "wir", "jetzt", "von", "kannst"]),
    .init(on: ["continua", "continuar", "sigue", "seguir", "retoma", "retomar", "reanuda", "reanudar", "termina", "terminar", "acaba", "acabar", "completa"], what: ["tarea", "trabajo", "pasos", "+resto", "=lo dejaste", "=lo dejamos"],
        past: ["ultima", "ultimo", "anterior", "pendiente", "interrumpida", "sin", "antes"], left: ["faltan", "falta", "restantes"],
        small: ["por", "favor", "con", "la", "el", "los", "las", "lo", "de", "del", "mi", "que", "donde", "desde", "ahora", "puedes"]),
    .init(on: ["continue", "continuez", "continuer", "reprends", "reprenez", "reprendre", "poursuis", "poursuivez", "poursuivre", "termine", "terminez", "terminer", "finis", "finissez", "finir"], what: ["tache", "travail", "etapes", "+reste", "=tu t es arrete", "=vous vous etes arrete"],
        past: ["derniere", "dernier", "precedente", "precedent", "interrompue", "inachevee", "avant"], left: ["restantes", "restant"],
        small: ["s", "il", "te", "vous", "plait", "avec", "la", "le", "les", "l", "ma", "de", "du", "qui", "ou", "d", "maintenant", "peux", "tu"]),
    .init(on: ["जारी रखो", "जारी रखें", "जारी रखिए", "जारी करो", "पूरा करो", "पूरा करें", "पूरा कीजिए", "पूरा कर दो", "पूरे करो", "पूरे करें", "खत्म करो", "खत्म करें", "आगे बढ़ाओ", "फिर से शुरू करो", "चालू रखो"], what: ["काम", "कार्य", "टास्क", "स्टेप", "स्टेप्स", "=जहां छोड़ा था"],
        past: ["पिछला", "पिछले", "पिछली", "आखिरी", "अधूरा", "अधूरे", "पहले"], left: ["बचा", "बचे", "बाकी"],
        small: ["कृपया", "को", "का", "की", "के", "मेरा", "मेरे", "वो", "वह", "वाला", "वाले", "हुआ", "हुए", "से", "अब"]),
    .init(on: ["ચાલુ રાખો", "આગળ વધારો", "આગળ વધો", "પૂરું કરો", "પૂરું કરી દો", "પૂર્ણ કરો", "પૂરા કરો", "ફરી શરૂ કરો"], what: ["કામ", "ટાસ્ક", "કાર્ય", "સ્ટેપ"], past: ["છેલ્લું", "છેલ્લા", "પાછલું", "પહેલાનું", "પહેલાં", "અધૂરું"], left: ["બાકી", "બાકીનું", "રહેલું"], small: ["કૃપા", "કરીને", "ને", "નું", "મારું", "તે", "પેલું", "હવે"]),
    .init(on: ["continua", "continuare", "riprendi", "riprendere", "prosegui", "proseguire", "finisci", "finire", "completa", "completare", "termina"], what: ["attivita", "compito", "lavoro", "passaggi", "+resto", "=eri rimasto", "=eravamo rimasti"],
        past: ["ultima", "ultimo", "precedente", "interrotta", "interrotto", "sospeso", "prima"], left: ["rimanenti"],
        small: ["per", "favore", "con", "l", "la", "il", "i", "gli", "le", "mia", "mio", "in", "da", "dal", "di", "dove", "ora", "puoi"]),
    .init(on: ["続けて", "続ける", "続行", "再開", "終わらせて", "仕上げて", "完了させて"], what: ["タスク", "作業", "仕事", "依頼", "手順", "+続き", "+残り"], past: ["前回", "前", "最後", "先ほど", "さっき", "途中", "中断した", "未完了"], left: [], small: ["の", "を", "に", "から", "して", "ください", "下さい", "お願い", "します"]),
    .init(on: ["계속", "이어서", "재개", "끝내", "마무리", "완료"], what: ["작업", "일", "요청", "단계", "+나머지"], past: ["마지막", "이전", "지난", "아까", "하던", "중단된", "중단한"], left: ["남은"], small: ["을", "를", "의", "해", "줘", "주세요", "하세요", "진행"]),
    .init(on: ["verder", "door", "doorgaan", "hervat", "hervatten", "afmaken", "af", "voltooi"], what: ["taak", "opdracht", "werk", "stappen", "+rest", "=je gebleven was", "=we gebleven waren"],
        past: ["laatste", "vorige", "onderbroken", "onvoltooide"], left: ["overige", "resterende"],
        small: ["alsjeblieft", "ga", "maak", "met", "de", "het", "mijn", "waar", "nu", "van", "kun", "je"]),
    .init(on: ["continue", "continua", "continuar", "retome", "retoma", "retomar", "termine", "termina", "terminar", "conclua", "concluir", "prossiga", "prosseguir", "acabe", "acabar"], what: ["tarefa", "trabalho", "etapas", "passos", "+resto", "=parou", "=paramos"],
        past: ["ultima", "ultimo", "anterior", "interrompida", "inacabada", "pendente"], left: ["restantes", "falta"],
        small: ["por", "favor", "com", "a", "o", "as", "os", "minha", "de", "da", "do", "que", "onde", "agora", "pode", "voce"]),
    .init(on: ["继续", "接着", "恢复", "完成", "做完"], what: ["任务", "工作", "事情", "步骤", "请求"], past: ["上一个", "上一次", "上个", "上次", "最后一个", "最后", "之前", "刚才", "未完成", "没做完", "中断"], left: ["剩下", "剩余"], small: ["那个", "的", "做", "请", "把", "吧"])
    ]
}
