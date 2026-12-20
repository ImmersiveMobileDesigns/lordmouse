import Foundation

/// What shouldn't be written to disk: a password, a code or a card's number somebody gave in a request, and the parts of a web address
/// that can hold a sign-in.
public enum Secrets {
    /// Whether a text holds one, or talks about one. It rather says yes too often.
    public static func holds(_ text: String) -> Bool { matches(any, own.reduce(text) { $0.replacingOccurrences(of: $1, with: " ") }) }
    /// Whether a question asks for one, so that its answer is one.
    public static func asked(_ question: String) -> Bool { matches(asks, question) }

    /// The addresses in a text without a name before the site, and without all that follows a "?" or "#".
    public static func bare(_ text: String) -> String {
        let t = text as NSString
        var out = "", from = 0
        for m in addresses.matches(in: text, range: NSRange(location: 0, length: t.length)) {
            out += t.substring(with: NSRange(location: from, length: m.range.location - from)) + bareAddress(t.substring(with: m.range))
            from = m.range.upperBound
        }
        return from == 0 ? text : out + t.substring(from: from)
    }
    private static func bareAddress(_ all: String) -> String {
        let short = all.firstIndex { $0 == "?" || $0 == "#" }.map { all[..<$0] } ?? all[...]
        let from = short.range(of: "://")?.upperBound ?? short.startIndex
        let site = short[from...].firstIndex(of: "/") ?? short.endIndex
        let name = short.lowercased().hasPrefix("mailto:") ? nil : short[from..<site].lastIndex(of: "@").map { short.index(after: $0) }
        return short[..<from] + short[(name ?? from)...] + (short.endIndex < all.endIndex ? "…" : "")
    }

    private static func matches(_ r: NSRegularExpression, _ t: String) -> Bool { r.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) != nil }

    /// LordMouse's own words about a password say nothing of it.
    private static let own = ["That's a password field. Please type it yourself.", "That was copied from a password manager. Please paste it yourself."]

    private static let addresses = regex(#"\b(?:(?:mailto:|[a-z][a-z0-9+.-]*://)[^\s"'<>“”‹›\\]+"#
        + #"|(?:[^\s"'<>“”‹›\\/@]+@)?(?:(?:[a-z0-9-]+\.)+[a-z]{2,}|localhost|\d+(?:\.\d+){3})(?::\d+)?[/?#][^\s"'<>“”‹›\\]*)"#)

    /// What a password is called in many languages. Some only as a whole word: in a sentence they are the start of others, as in
    /// "la parola", "gesloten", and the Korean for cryptocurrency.
    private static let passwords = #"pass ?-?word|passwd|passcode|passphrase|passwort|kennwort|contraseñ|mot de passe|wachtwoord|\bsenha\b|पासवर्ड|પાસવર્ડ|パスワード|비밀번호|암호(?:는|은|가|를|을|도|의|로|야|입니다|이야)?\b|"#
        + #"密码|密碼|口令|парол|hasło|şifre|\bparol(?:im|ni|u|um|un)?\b|lösenord|heslo|jelszó|salasana|adgangskode|passord|κωδικό|كلمة المرور|كلمة السر|סיסמה|รหัสผ่าน|mật khẩu|kata sandi|lozink|contrasenya|palavra-passe|slaptažod|\bgesl(?:o|a|u|om)\b|कूटशब्द"#
    /// Keys by how they begin, whoever makes them, and what else is always secret.
    private static let keys = #"api key|secret key|ओटीपी|ઓટીપી|(?-i:\bsk-[\w-]{8,}|\bgh[pousr]_\w{8,}|\bgithub_pat_\w+|\bAKIA[0-9A-Z]{8,}|\bxox[a-z]-[\w-]+|\bAIza[\w-]{20,}|-----BEGIN [A-Z ]*PRIVATE KEY)"#
    private static let codes = "pin|otp|cvv|cvc|csc|tan|c[oó]d(?:e|igo|ice)"
    private static let codesJoined = "(?:कोड|કોડ|验证码|驗證碼|認証コード|確認コード|인증 ?(?:번호|코드))"
    /// A card's or an ID's number: all in one, or in fours. A phone number has fewer digits, or other groups.
    private static let cards = #"\b\d{13,19}\b|\b\d{4}[ -]\d{4}[ -]\d{4}(?:[ -]\d{1,7})?\b|\b\d{4}[ -]\d{6}[ -]\d{5}\b"#
    private static let any = regex(#"\#(passwords)|\#(keys)|\b(?:\#(codes)|card)\b\D{0,16}\d{3,}|\d{3,}\D{0,16}\b(?:\#(codes)|card)\b|\#(codesJoined)\D{0,16}\d{3,}|\d{3,}\D{0,16}\#(codesJoined)|\#(cards)"#)
    private static let asks = regex(#"\#(passwords)|\#(keys)|\b(?:\#(codes))\b|card number|\#(codesJoined)"#)
    private static func regex(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
}

extension History.Entry {
    /// Why some of an entry's words aren't there.
    public enum Kept: String, Sendable { case secret, privateWindow, shortened }
    /// The same request can be asked again: its words are all here, and they are the person's.
    public var repeatable: Bool { kept == nil && via != "live" }
    /// Nothing of what was asked or came of it, only that there was something.
    var isWithoutWords: Bool { kept == Kept.secret.rawValue || kept == Kept.privateWindow.rawValue }
    public func without(_ why: Kept) -> Self {
        var e = self
        e.kept = why.rawValue; e.request = why == .privateWindow ? "(not kept: private window)" : "(not kept)"; e.results = []; e.steps = []
        return e
    }

    /// As it may be written down: without its words when there is a secret in them, and web addresses with only their site and page.
    func fitToKeep() -> Self {
        if isWithoutWords { return without(Kept(rawValue: kept ?? "") ?? .secret) }
        // Beside LordMouse's own words in another language only the English ones can be told apart from a secret.
        let said = results.flatMap { r in r.english.map { !Secrets.holds($0) && Secrets.asked($0) ? [$0] : [r.text, $0] } ?? [r.text] }
        if ([request] + steps + said).contains(where: Secrets.holds) { return without(.secret) }
        var e = self
        e.request = Secrets.bare(request); e.steps = steps.map(Secrets.bare)
        for i in e.results.indices { e.results[i].text = Secrets.bare(e.results[i].text); e.results[i].english = e.results[i].english.map(Secrets.bare) }
        if e.request != request { e.kept = Kept.shortened.rawValue }
        return e
    }
}
extension Notification.Name {
    /// Something was added to History or taken out of it.
    public static let historyChanged = Notification.Name("LordMouse.historyChanged")
}
