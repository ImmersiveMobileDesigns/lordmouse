import Foundation

/// Whether what the AI said would be on screen after its last step really came up. Then its "Done" needs no other look.
extension Agent {
    enum Proof: Equatable {
        case yes, notYet
        /// The words were there before the step.
        case old
        /// Something went wrong.
        case no
    }

    /// Not if the words were on screen already, as when a page tells the AI what to expect, and never beside something that reads like a problem.
    static func proved(_ expect: String, before: [String], now: [String]) -> Proof {
        func there(_ l: String) -> Bool { Language.wasSaid(expect, in: l) }
        func bare(_ l: String) -> String { l.trimmingCharacters(in: .whitespaces) }
        let old = Set(before.map(bare))
        if now.contains(where: { isTrouble($0, new: !old.contains(bare($0))) }) { return .no }
        if expect.filter({ $0.isLetter || $0.isNumber }).count < 2 || before.contains(where: there) { return .old }
        // "Changes will be saved when you're back online", "Replace the last saved version?": it isn't so, or not yet.
        let said = now.filter(there)
        if said.contains(where: { $0.count <= 200 && isMaybe($0) }) { return .notYet }
        // A line that says a lot more than what was expected is about something more as well, in any language.
        // Chinese, Japanese and Korean say in one character what others say in about three.
        func long(_ t: String) -> Int { t.unicodeScalars.reduce(0) { $0 + ($1.value >= 0x2E80 ? 3 : 1) } }
        return said.contains { long($0) <= long(expect) + 30 } ? .yes : .notYet
    }

    static func cameTrue(_ expect: String, before: [String], now: [String]) -> Bool { proved(expect, before: before, now: now) == .yes }

    /// Whether a line is a question, or says of something that it is still to come, was before, or isn't at all.
    static func isMaybe(_ line: String) -> Bool { line.range(of: maybe, options: .regularExpression) != nil }
    /// Whether a line on screen reads like something went wrong. Taking too much for that costs one more look by the AI; taking too little
    /// would tell the person that something worked when it didn't. `new`: it wasn't there before the step, so a plain "not" counts as well.
    static func isTrouble(_ line: String, new: Bool = true) -> Bool { line.range(of: trouble, options: .regularExpression) != nil || (new && line.count <= 200 && notFound(line)) }

    private static let maybe = #"(?i)[?？¿]|(?:…|\.\.\.)\s*$|\b(?:0|no|not|nothing|never|yet|will|would|when|once|if|until|unless|before|after|later|soon|pending|waiting|queued|last|previous(?:ly)?"#
        + #"|nichts?|noch|kein\w*|wird|werden|sobald|wenn|falls|zuletzt|nada|aún|todavía|sin|cuando|será[ns]?|últim[oa]s?|ningún\w*|rien|aucune?|encore|sera|seront|quand|lorsque|derni(?:er|ère)s?"#
        + #"|niente|nulla|nessun\w*|ancora|sarà|saranno|quando|ultim[oa]|niets?|geen|nog|wordt|worden|zodra|wanneer|laatst|ainda|nenhum\w*|serão)\b"#
        + #"|अभी|जब|नहीं|હજુ|જ્યારે|નથી|まだ|ません|ない|予定|아직|않|없|尚未|还没|還沒|没有|沒有|将|將"#
    private static let trouble = #"(?i)\b(?:errors?|fail(?:s|ed|ure)?|unable|invalid|denied|declined|rejected|problems?|wrong|warning|required|are you sure|try again|unsaved|unsent|undelivered|(?:could|did|was|can|is)n['’]t|cannot|can['’]t|could not|not (?:saved|sent|found|allowed|possible))\b"#
        + #"|fehler|fehlgeschlagen|nicht gespeichert|konnte nicht|no se (?:pudo|ha podido)|fall[oó]\b|erreur|échec|échoué|impossible|errore|impossibile|non riuscit|\bfout|mislukt|\berro\b|falh(?:a|ou)|não foi possível"#
        + #"|त्रुटि|विफल|असफल|ભૂલ|નિષ્ફળ|エラー|失敗|できません|오류|실패|못했|错误|失败|无法|未能"#
}
