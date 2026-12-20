import AppKit
import Testing
@testable import LordMouseCore

/// Which languages are read in a picture. Pictures here are drawn by the test itself, none is of the screen.
@Suite(.serialized) struct SightLanguageTests {
    private let mac14: Set = ["en-US", "fr-FR", "it-IT", "de-DE", "es-ES", "pt-BR", "zh-Hans", "zh-Hant", "yue-Hans", "yue-Hant", "ko-KR", "ja-JP", "ru-RU", "uk-UA", "th-TH", "vi-VT"]
    private let window = CGRect(x: 100, y: 100, width: 700, height: 200)

    /// Words from left to right, 220 points apart.
    private func row(_ words: [String]) -> Eyes.Look {
        let c = CGContext(data: nil, width: 1400, height: 400, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
        c.scaleBy(x: 2, y: 2)
        c.setFillColor(CGColor(gray: 0.96, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 700, height: 200))
        for (i, w) in words.enumerated() { c.textPosition = CGPoint(x: 30 + i * 220, y: 100); CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: w, attributes: [.font: NSFont.systemFont(ofSize: 20)])), c) }
        return Eyes.Look(image: c.makeImage()!, frame: window)
    }

    @Test func theWritingOfARequestAndOfALanguage() {
        #expect(Sight.Script.inside("нажми New Game") == [.cyrillic, .latin] && Sight.Script.inside("Ρυθμίσεις") == [.greek] && Sight.Script.inside("حذف") == [.arabic] && Sight.Script.inside("מחק") == [.hebrew])
        #expect(Sight.Script.inside("ลบ") == [.thai] && Sight.Script.inside("மேலும்") == [.other] && Sight.Script.inside("größer, Şterge, Trò chơi") == [.latin] && Sight.Script.inside("12 €") == [])
        #expect(["uk-UA", "sr-Latn-RS", "sr", "zh-Hant-TW", "ars-SA", "nb-NO", "iw", "ta-IN"].map(Sight.Script.of) == [.cyrillic, .latin, .cyrillic, .han, .arabic, .latin, .hebrew, .other])
    }

    @Test func thePersonsLanguagesAreAmongThoseRead() {
        let all = mac14.union(["pl-PL", "tr-TR", "no-NO", "nb-NO", "ar-SA", "ars-SA"])
        // What it read before comes first, and only the person's own are added to that.
        #expect(Sight.Script.latin.languages(["en-IN"], all) == ["en-US", "de-DE", "fr-FR", "es-ES", "it-IT", "pt-BR", "nl-NL"])
        #expect(Sight.Script.latin.languages(["pl-PL", "de-AT"], all) == ["de-DE", "en-US", "fr-FR", "es-ES", "it-IT", "pt-BR", "nl-NL", "pl-PL"])
        #expect(Sight.Script.cyrillic.languages(["uk"], all) == ["uk-UA", "ru-RU", "en-US"] && Sight.Script.arabic.languages([], all) == ["ar-SA", "ars-SA", "en-US"])
        #expect(Sight.Script.arabic.works(all) && !Sight.Script.arabic.works(mac14) && !Sight.Script.hindi.works(mac14) && Sight.Script.thai.works(mac14) && !Sight.Script.other.works(all))
        // One more reading for a language the person uses, and none for the others.
        Words.$ownCodes.withValue(["ru-RU", "en-US"]) { #expect(Sight.scripts(for: "press Play") == [.latin, .cyrillic]) }
        Words.$ownCodes.withValue(["en-US"]) { #expect(Sight.scripts(for: "press Play") == [.latin] && Sight.scripts(for: "нажми Play") == [.cyrillic, .latin]) }
    }

    @Test func saysPlainlyWhichLanguageIsMissing() {
        func lacks(_ request: String, _ own: [String] = ["en-US"]) -> String? { Sight.missing(request, own: own, among: mac14) }
        #expect(lacks("press Play") == nil && lacks("нажми Играть") == nil && lacks("設定") == nil)
        #expect(lacks("खेल दबाओ") == "hi" && lacks("Ρυθμίσεις") == "el" && lacks("حذف") == "ar" && lacks("மேலும்") == "ta" && lacks("მეტი") == "ka")
        // The person's own language with these letters, not the most common one.
        #expect(lacks("खेल", ["mr-IN"]) == "mr" && lacks("حذف", ["en-US", "fa-IR"]) == "fa")
        // Accents need their own language. An English name doesn't, and neither does somebody else's.
        #expect(lacks("Törlés", ["hu-HU", "en-US"]) == "hu" && lacks("Play", ["hu-HU"]) == nil && lacks("Törlés", ["de-DE"]) == nil && lacks("café", ["en-GB"]) == nil)
        #expect(Sight.name("hu", in: Locale(identifier: "en")) == "Hungarian" && Sight.name("hi", in: Locale(identifier: "de")) == "Hindi")
    }

    @Test func theListForSettings() {
        let names = Sight.names(mac14, in: Locale(identifier: "en"))
        #expect(names.contains("English") && names.contains("Ukrainian") && names.count(where: { $0.contains("Chinese") }) == 2 && names == names.sorted() && Set(names).count == names.count)
        #expect(Sight.languages.count == Set(Sight.languages).count && Sight.languages.count > 10)
    }

    /// Look-alikes still never slip past the rules, and Russian words stay Russian.
    @Test func russianWordsStayAndLookAlikesAreStillCaught() {
        #expect(Sight.plainLetters("Рай") == "Рай" && Sight.plainLetters("Рау now") == "Pay now" && Sight.plainLetters("Рау Рай") == "Pay Рай" && Sight.plainLetters("Рayé") == "Payé")
        #expect(Sight.plainLetters("Сор", .cyrillic) == "Сор")
        let w = Sight.Word(text: "Рау rent", sure: true, frame: window, script: .cyrillic)
        #expect(Risk.reason(Sight.control(w, window: window), request: "") == "pay")
        // Also when it is one part of a longer text.
        let part = Sight.find("Рау", in: [w])
        #expect(part.count == 1 && part[0].whole != nil && Risk.reason(Sight.control(part[0], window: window), request: "") == "pay")
    }

    /// The first word of an Arabic line is the one at the right.
    @Test func aPartOfAnArabicTextLiesAtTheOtherEnd() {
        let line = Sight.Word(text: "لعبة جديدة", frame: CGRect(x: 100, y: 100, width: 200, height: 16))
        let first = Sight.find("لعبة", in: [line]), last = Sight.find("جديدة", in: [line])
        #expect(first.count == 1 && first[0].frame.minX > 200 && last.count == 1 && last[0].frame.maxX < 220)
        #expect(Sight.find("لعبة", in: [.init(text: "لعبة 12 جديدة", frame: line.frame)]).isEmpty)
        let s = "one two", box = CGRect(x: 0, y: 0, width: 100, height: 10)
        let cut = Sight.backwards(s, box, [40...60]) { i in s[i].isWhitespace ? nil : CGRect(x: i < s.firstIndex(of: " ")! ? 60 : 0, y: 0, width: 40, height: 1) }
        #expect(cut.map(\.0) == ["one", "two"] && cut.map(\.1.minX) == [60, 0])
        // A word that has no place: nothing is split, rather than put in the wrong spot.
        #expect(Sight.backwards(s, box, [40...60]) { _ in nil }.map(\.1) == [box])
    }

    /// The words of every language this macOS has, in their right places, and never counted as sure where the rules don't know the words.
    @Test func readsTheLanguagesThisMacHas() async throws {
        for (own, words, script) in [("ru-RU", ["Новая игра", "Удалить", "Выход"], Sight.Script.cyrillic), ("uk-UA", ["Нова гра", "Видалити", "Вихід"], .cyrillic), ("ar-SA", ["لعبة جديدة", "حذف", "الإعدادات"], .arabic),
                                     ("th-TH", ["เกมใหม่", "ลบ", "ออก"], .thai), ("pl-PL", ["Nowa gra", "Zapłać", "Wyjście"], .latin), ("tr-TR", ["Yeni oyun", "Değiştir", "Çıkış"], .latin)] where Sight.supported.contains(own) {
            try await Words.$ownCodes.withValue([own]) {
                let read = try await Sight.read(row(words), script)
                for (i, w) in words.enumerated() {
                    let hits = Sight.find(w, in: read), at = window.minX + 30 + CGFloat(i) * 220
                    #expect(hits.count == 1 && hits[0].frame.minX > at - 12 && hits[0].frame.maxX < at + 160, "\(own) \(w): \(read)")
                    if !script.hasRules { #expect(hits.allSatisfy { !$0.sure }) }
                }
            }
        }
    }
}
