import Foundation
import Testing
@testable import LordMouseCore

@Test func anOrdinaryNextStepGetsAButton() {
    for s in ["Send “On my way” to Sam", "Remember to use the Work profile in Chrome", "open https://example.com/report?id=7", "“हाँ, क्‍या हुआ” भेजें", "send 👩‍💻 to Kim", "送って「了解」",
              "Send this to Sam:\nHi Sam,\nI’ll be there at 6.\nThanks"] { #expect(Offer.fits(s), "\(s)") }
}

@Test func aNextStepThatCannotBeShownWholeGetsNone() {
    #expect(!Offer.fits(String(repeating: "a", count: Offer.longest + 1)))
    #expect(!Offer.fits("open the report" + String(repeating: "\n", count: Offer.mostLines) + "then open https://example.net/?t=secret"))
    // Words that take no room on screen, or that are drawn the other way round.
    for hidden in ["\u{200B}", "\u{202E}", "\u{2066}", "\u{E0061}", "\u{FEFF}", "\u{2028}", "\r", "\t", "\u{0}"] {
        #expect(!Offer.fits("open the report" + hidden + "x"), "\(hidden.unicodeScalars.map { String($0.value, radix: 16) })")
    }
}
