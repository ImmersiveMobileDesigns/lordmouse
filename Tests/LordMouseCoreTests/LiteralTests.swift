import Foundation
import Testing
@testable import LordMouseCore

@Suite(.asksAsUsual) struct LiteralTests {
    @Test func wordsToTypeAreKeptToTheLast() {
        for (said, does) in [("type how are you?", "type how are you?"), ("please type see you tomorrow, thank you", "type see you tomorrow, thank you"), ("type thank you", "type thank you"),
                             ("remember to say thank you", "remember to say thank you"), ("remember that I like tea, thanks.", "remember that I like tea, thanks"), ("press Save, please", "press Save"), ("save please.", "save")] {
            #expect(Language.clean(said) == does, "\(said)")
        }
        for (said, does) in [("type buy milk; delete old list", ["type buy milk; delete old list"]), ("type milk, then press Save", ["type milk", "press Save"]),
                             ("type milk then please press Save", ["type milk", "press Save"]), ("type hello then undo", ["type hello", "undo"]), ("type a; b", ["type a; b"]),
                             ("type now and then we met", ["type now and then we met"]), ("open Notes; press Save", ["open Notes", "press Save"]), ("please type salt and open jars", ["type salt and open jars"])] {
            #expect(Language.steps(said) == does, "\(said)")
        }
        #expect(Language.instant("type Are you there?") == .type(text: "Are you there?", field: nil))
        #expect(Language.instant("type hello in the search box.") == .type(text: "hello", field: "search"))
        #expect(Language.everythingTyped("type I live in the city?") == "I live in the city?")
        #expect(Language.instant("Scroll down, please.") == .scroll(.down) && Quick.find("Next tab please!") == Quick(.tab(.next)))
    }
    @Test func onlyTheVeryWordsAreTyped() {
        for (s, t) in [("type hello", "hello"), ("Type see you tomorrow, thank you", "see you tomorrow, thank you"), ("type \"the end\"", "the end"), ("type \"back in five, press on\"", "back in five, press on"), ("please type 42.5", "42.5"), ("type “see you in Paris”", "see you in Paris")] {
            #expect(Language.literal(s) == t, "\(s)")
        }
        for s in ["type a short thank-you note", "type my address", "type hello and press enter", "type hello in the search box", "write hello", "type it again", "type", "type the total from the invoice", "type \"a\" and \"b\"", "type hello in Notes", "type hello in Message", "type thanks to the team in Slack", "type hello, press enter", "type hello and make it bold",
                  "type good morning in French", "type five facts about dogs", "type five jokes", "type 10 random numbers", "type three short jokes", "type hello twice", "type hello three times", "type hello. Then send it", "open Notes", ""] { #expect(Language.literal(s) == nil, "\(s)") }
        // Speech recognition ends what it hears with a full stop. Quotes and "…" say that it belongs there.
        #expect(Language.spokenText("Hello there.", in: "Type Hello there.") == "Hello there" && Language.spokenText("Are you there?", in: "Type Are you there?") == "Are you there?")
        #expect(Language.spokenText("The end.", in: "type “The end.”") == "The end." && Language.spokenText("Well..", in: "type Well..") == "Well..")
    }
    /// "Write an email to Rosa" says what to write, and there is nobody here to find the words. Everything else after "write" is typed.
    @Test func whatHasToBeThoughtUpIsNotTypedAsItIs() async {
        let compose = ["write an email to Rosa", "Write an e-mail to Rosa about the trip.", "please write a short summary at the end", "write a message to Sam saying I'm late", "write a poem", "write me a story about a fox", "write a very short thank-you note", "write some haikus", "write a reply",
                       "write a friendly reply to this", "write a follow-up email", "write an email to Rosa in Mail", "can you write a letter to my landlord?", "write up a summary of this page", "write a two-line introduction, then stop"]
        let type = ["write my name is Sam", "write thank you", "write hello", "write \"an email to Rosa\"", "write “a poem”", "write a letter opener is on the desk", "write a man walks into a bar", "write the end", "write a mail carrier came by", "write an apple a day", "write I sent an email to Rosa", "write some notes were missing", "write a story is born",
                    "type an email to Rosa", "type a poem", "enter a message", "schreib eine E-Mail an Rosa", "write message to Rosa", "write a", "write"]
        for s in compose { #expect(Language.isToCompose(s), "\(s)") }
        for s in type { #expect(!Language.isToCompose(s), "\(s)") }
        for s in compose.dropLast() + type.dropLast(2) where !s.hasPrefix("schreib") {
            let e = Engine(), pid: pid_t = 999_999
            e.problem = { Said("There's no AI in this test.") }
            nonisolated(unsafe) var shown: [String] = []
            e.dryRun = true
            e.onTarget = { _ in }
            e.onStep = { _, _ in }
            let boxes = [Control(role: "TextArea", label: "Note", frame: CGRect(x: 0, y: 0, width: 100, height: 100))]
            let o = await e.perform(s, pid: pid, controls: boxes).0
            shown.append(o.english)
            #expect(o.ok == type.contains(s) && e.needsAI == compose.contains(s), "\(s): \(shown)")
            if o.ok { #expect(o.english.hasPrefix("Your turn: Type “"), "\(o.english)") } else { #expect(o.english.contains("say “type”")) }
        }
        // With an AI that can take over, it does. What another program sends is shown to the person before it is typed.
        let e = Engine(); e.canHandOver = true
        #expect(await !e.perform("write an email to Rosa", pid: 999_999, controls: []).0.ok && e.stuck && !e.needsAI)
        let other = Engine(); other.fromPerson = false
        #expect(await !other.perform("write an email to Rosa", pid: 999_999, controls: []).0.english.contains("say “type”"))
    }
    @Test func keysAreKnownByTheirNames() {
        for (s, k) in [("press delete", "delete"), ("press the del key", "delete"), ("press forward delete", "forwarddelete"), ("press home", "home"), ("press End", "end"), ("press page down", "pagedown"), ("press F5", "f5"), ("hit f12", "f12"),
                       ("press shift end", "shift+end"), ("press command page up", "cmd+pageup"), ("press command+shift+delete", "cmd+shift+delete")] {
            #expect(Language.instant(s) == .key(k), "\(s)")
            #expect(KeyCombo.canonical(k).flatMap { $0.split(separator: "+").last.map(String.init) }.map { Hands.codes[$0] != nil } == true, "\(k)")
        }
        #expect(Language.instant("press home page") == nil && Language.instant("press f13") == nil && Language.instant("page down") == .scroll(.down))
        // Delete away from a text box may delete something, so it asks. In one it only takes a character.
        #expect(Policy.deleteKeys.contains("delete") && Policy.deleteKeys.contains("forwarddelete") && Policy.closingKeys.contains("shift+cmd+delete"))
        #expect(Language.isAlsoAButton("delete", in: [c("Delete")]) && !Language.isAlsoAButton("delete", in: [c("Save")]) && !Language.isAlsoAButton("pagedown", in: [c("Pagedown")]))
    }
    @Test func theClosestNameIsChosenCautiously() {
        let s = [c("Save as"), c("Export invoice"), c("Print"), c("New tab")]
        #expect(Language.closest("export the invoice please", in: s)?.label == "Export invoice")
        #expect(Language.closest("open a new tab", in: s)?.label == "New tab")
        #expect(Language.closest("delete everything", in: s) == nil)
        #expect(Language.closest("save", in: [c("Save as"), c("Save all")]) == nil)
    }
    @Test func withoutAnAIAClearlyMatchingButtonIsPressed() async {
        let e = Engine(), pid: pid_t = 999_999
        final class Pressed: @unchecked Sendable { var names: [String] = [], asked = 0 }
        let p = Pressed()
        e.problem = { Said("No AI.") }
        e.hands = { c, _, _ in p.names.append(c.leaf); return .worked("Pressed it") }
        e.confirm = { _ in p.asked += 1; return false }
        let here = [c("Export invoice"), c("Print"), c("Send message")]
        let did = await e.perform("export my invoice file", pid: pid, controls: here)
        #expect(did.0.ok && did.1 == "closest name" && p.names == ["Export invoice"])
        // A risky one asks as ever, and what fits nothing is left alone.
        #expect(!(await e.perform("send my message now", pid: pid, controls: here)).0.ok && p.asked == 1 && p.names.count == 1)
        #expect(!(await e.perform("water the plants", pid: pid, controls: here)).0.ok && e.needsAI && p.names.count == 1)
        // "Press Delete" is the button where there is one. Where two are called that, it is neither of them nor the key.
        e.confirm = { q in p.asked += 1; p.names.append("? " + q.said.english); return false }
        _ = await e.perform("press delete", pid: pid, controls: [c("Delete")])
        #expect(p.names.last == "? Press Delete" && p.names.count == 2)
    }
}
