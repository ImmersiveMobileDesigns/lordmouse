import AVFoundation
import Testing
@testable import LordMouseCore

private func heard(_ t: String, _ sure: Float, _ l: String) -> TwoLanguages.Heard { .init(text: t, sure: sure, least: sure / 2, language: l) }

/// The English ones are what Apple's recogniser made of these sentences on a Mac, with how sure it was.
@Test func theLanguageThatMakesSenseCounts() {
    for (en, sure, de) in [("Definitely lets de nachricht und antwalte das es spetter comeme.", Float(0.46), "Öffne die letzte Nachricht und antworte, dass ich später komme."), ("Nach undenskollen.", 0.5, "Nach unten scrollen."), ("And Rücker auf Zenden.", 0.4, "Drücke auf Senden.")] {
        #expect(TwoLanguages.better(heard(en, sure, "en"), heard(de, 0.85, "de")).language == "de", "\(de)")
        #expect(TwoLanguages.better(heard(de, 0.85, "de"), heard(en, sure, "en")).language == "de", "\(de)")
    }
    #expect(TwoLanguages.better(heard("Open the last message.", 0.92, "en"), heard("Oben die Last Mäßig.", 0.5, "de")).language == "en")
    #expect(TwoLanguages.better(heard("Akiri, Sandesh, Kholo, or Jawab Do.", 0.48, "en"), heard("आखिरी संदेश खोलो और जवाब दो", 0.8, "hi")).language == "hi")
    // In doubt the first, and only one of them hearing anything settles it.
    #expect(TwoLanguages.better(heard("Stop.", 0.6, "en"), heard("Stopp.", 0.62, "de")).language == "en")
    #expect(TwoLanguages.better(heard("", 0, "en"), heard("Hallo", 0.3, "de")).language == "de" && TwoLanguages.better(heard("Hello", 0.3, "en"), heard(" ", 0, "de")).language == "en")
    // One that doesn't tell how sure it is: then only the words count.
    #expect(TwoLanguages.better(heard("Open the last message.", 0.9, "en"), heard("Oben die letzte Nachricht", 0, "de")).language == "en")
}

@Test func anAnswerIsReadInItsOwnLanguage() {
    #expect(TwoLanguages.toRead("Die Rechnung ist seit gestern bezahlt.", usual: "en", other: "de-DE") == "de")
    #expect(TwoLanguages.toRead("The invoice was paid yesterday.", usual: "en", other: "de-DE") == nil)
    #expect(TwoLanguages.toRead("Die Rechnung ist bezahlt.", usual: "en", other: "") == nil && TwoLanguages.toRead("Die Rechnung ist bezahlt.", usual: "de", other: "de-AT") == nil)
}
