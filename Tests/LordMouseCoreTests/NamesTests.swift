import Foundation
import Testing
@testable import LordMouseCore

struct NamesTests {
    private func apps(_ names: String...) -> [String: URL] { Dictionary(uniqueKeysWithValues: names.map { (Language.norm($0), URL(fileURLWithPath: "/A/\($0).app")) }) }
    private func name(_ said: String, _ a: [String: URL], heard: Bool = false) -> String? { Finder_.closest(said, apps: a, heard: heard)?.name }

    @Test func aPartOfAnAppsNameOpensIt() {
        let a = apps("Google Chrome", "WhatsApp", "Microsoft Word", "Calculator", "Adobe Photoshop 2025", "Adobe Photoshop 2024", "Adobe Illustrator 2025", "Visual Studio Code", "Firefox Developer Edition", "App Store")
        for (said, app) in [("Photoshop", "Adobe Photoshop 2025"), ("the Illustrator", "Adobe Illustrator 2025"), ("Word", "Microsoft Word"), ("visual studio", "Visual Studio Code"), ("Firefox", "Firefox Developer Edition"), ("Chrome", "Google Chrome"), ("store", "App Store")] {
            #expect(name(said, a) == app, "\(said)")
        }
        // Whole words only, and never two that fit as well.
        for said in ["Wor", "shop", "co", "the moon"] { #expect(name(said, a) == nil, "\(said)") }
        #expect(name("Mail", apps("Mimestream Mail", "Proton Mail")) == "Proton Mail" && name("Notes", apps("Sharp Notes", "Quick Notes")) == nil)
        #expect(name("Tuner", ["wifi tuner": URL(fileURLWithPath: "/System/Library/CoreServices/Applications/Wifi Tuner.app")]) == nil)
    }
    @Test func aSmallTypoOpensTheOneAppItIsClosestTo() {
        let a = apps("Google Chrome", "WhatsApp", "Microsoft Word", "Calculator", "Mail")
        for (said, app) in [("claculator", "Calculator"), ("the calulator", "Calculator"), ("whatsap", "WhatsApp"), ("calcualtor", "Calculator")] { #expect(name(said, a) == app, "\(said)") }
        for said in ["wordy", "mall", "calendar", "crome"] { #expect(name(said, a) == nil, "\(said)") }
        // A well-known site is that site, never a near-miss of some app's name.
        #expect(name("gmail", a) == "mail.google.com" && name("youtub", apps("YouTuba")) == nil)
        #expect(name("Tolvene", apps("Tolvena", "Tolveno")) == nil)
    }
    @Test func whatWasOnlyTypedIsNotMatchedByItsSound() {
        let a = apps("Claude", "Slack")
        #expect(name("the cloud", a) == nil && name("the cloud", a, heard: true) == "Claude")
        // What is called that comes before what only sounds like it.
        #expect(name("cloud", apps("Claude", "Cloud"), heard: true) == "Cloud")
    }

    // MARK: how names sound

    @Test func anAppIsFoundByHowItSounds() {
        let a = apps("Claude", "Calculator", "Notepad", "Google Chrome", "Slack", "Spotify")
        for (heard, app) in [("the cloud", "Claude"), ("Clawed", "Claude"), ("Klaude", "Claude"), ("Slak", "Slack"), ("Spottify", "Spotify"), ("note pad", "Notepad")] {
            #expect(Names.like(heard, apps: a)?.name == app, "\(heard)")
        }
        // Other words, however few letters away, open nothing.
        for heard in ["class", "cold", "glad", "claims", "clear", "inbox", "the second one", "slow", "it", "notes", "party", ""] { #expect(Names.like(heard, apps: a) == nil, "\(heard)") }
        // Two that fit equally well: neither.
        #expect(Names.like("tolvane", apps: apps("Tolvena", "Tolveno")) == nil)
    }
    @Test func aVerbWrittenIntoANameComesOff() {
        for (said, want) in [("OpenClaud.", "Open Claud"), ("CloseSpotify", "Close Spotify"), ("OpenOffice", "OpenOffice"), ("Open Claude.", "Open Claude."), ("Opening", "Opening"), ("Open", "Open"), ("OpenClaude and wait", "OpenClaude and wait")] {
            #expect(Names.apartAgain(said) { $0 == "OpenOffice" } == want, "\(said)")
        }
    }
    @Test func onlyNamesSomebodySaysAreExpected() {
        #expect(Names.openApps(["Claude", "claude", "", "A very long title of some window", "Orbit Desk"]) == ["Claude", "Orbit Desk"])
        #expect(Names.distance("claculator", "calculator") == 1 && Names.distance("abc", "") == 3 && Names.distance("abc", "abd") == 1)
    }
}

@Test func thePersonsOwnNamesArePutRight() {
    let own = ["Mirella", "ChatVia", "Orbit Desk"]
    #expect(Names.mend("Reply to Marella.", own: own) == "Reply to Mirella.")
    #expect(Names.mend("What is Marella's number?", own: own) == "What is Mirella's number?")
    #expect(Names.mend("Open chat via.", own: own) == "Open ChatVia.")
    #expect(Names.mend("open orbit desk and press Save", own: own) == "open Orbit Desk and press Save")
    // Ordinary words, other names, and a sentence's first word stay.
    for same in ["open the chat by the window", "Moral support for Marcus", "press Save", "", "Marble floors", "Tell Mirella I will be late"] { #expect(Names.mend(same, own: own) == same) }
    #expect(Names.mend("Reply to Marella.", own: []) == "Reply to Marella.")
    // Another person's name is not a misspelling.
    for same in ["Send it to Carla", "Call Daniel", "Ask Marks", "Write to Christian", "Reply to Maria"] { #expect(Names.mend(same, own: ["Carol", "Danielle", "Marcus", "Christina", "Mario"]) == same) }
    // Letters beyond English, and signs alone, go through as they are.
    for same in ["Zoë’s “résumé” — ок", "… , 🙂 ’s", "मेरा नाम"] { #expect(Names.mend(same, own: ["Zoé", "ChatVia"]) == same) }
}
