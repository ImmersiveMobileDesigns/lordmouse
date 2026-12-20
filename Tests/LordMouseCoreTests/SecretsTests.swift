import Foundation
import Testing
@testable import LordMouseCore

/// What History keeps, and what it leaves out.
@Suite struct SecretsTests {
    @Test func aSecretIsKnownInManyLanguagesAndByHowAKeyBegins() {
        for x in ["mein Passwort ist swordfish", "la contraseña es swordfish", "mot de passe swordfish", "パスワードは swordfish", "密码 swordfish", "비밀번호는 swordfish", "parol swordfish", "use sk-made-up-key-123456",
                  "ghp_abcdefgh1234567890", "github_pat_11ABC", "AKIAABCDEFGHIJKLMNOP", "xoxb-1234-abcd", "el código es 48213", "验证码 48213", "認証コードは 48213", "geslo je swordfish", "암호는 swordfish",
                  "4111 1111 1111 1111", "4111-1111-1111-1111", "my number is 2345 6789 0123", "my pin is 1440"] { #expect(Secrets.holds(x), "\(x)") }
    }
    @Test func ordinaryWordsAndNumbersAreNoSecret() {
        for x in ["is the shop gesloten", "암호화폐 시세 보여줘", "1440", "+91 98765 43210", "call 0049 170 1234567", "919876543210", "2026 1224", "cherche les paroles de la chanson", "scrivi una parola", "pin the note to the top",
                  "ask-me-anything about risk-assessment", "open the QR code page", "task-management tools", "the taxi to 12 High Street", "open Notes", "रोज़ा को संदेश भेजो"] { #expect(!Secrets.holds(x), "\(x)") }
    }
    @Test func aQuestionForASecret() {
        for x in ["Wie lautet das Passwort?", "¿Qué código te enviaron?", "Quel est le mot de passe ?", "验证码是什么？", "What is the PIN?", "Which code did they send you?"] { #expect(Secrets.asked(x), "\(x)") }
        for x in ["Which song?", "Quelle chanson, avec les paroles ?"] { #expect(!Secrets.asked(x), "\(x)") }
    }

    @Test func anAddressKeepsItsSiteAndPathOnly() {
        for (long, short) in [
            (#"open {"name":"https://me:pw@example.com/inbox?token=abc#frag"}: Opened it"#, #"open {"name":"https://example.com/inbox…"}: Opened it"#),
            ("Opening shop.example/cart?id=7&key=zz…", "Opening shop.example/cart…"),
            ("Opening https://example.com#access_token=abc", "Opening https://example.com…"),
            ("http://localhost:3000/a?b http://127.0.0.1:8080/x#y", "http://localhost:3000/a… http://127.0.0.1:8080/x…"),
            ("me:pw@example.com/inbox", "example.com/inbox"),
            ("mailto:sam@example.com?body=hello", "mailto:sam@example.com…"),
            ("öffne „https://example.com/ä?x=1“ 🐭 bitte", "öffne „https://example.com/ä…“ 🐭 bitte"),
        ] { #expect(Secrets.bare(long) == short) }
        for same in ["Is it done? Yes: page #3 of notes.txt", "write to sam@example.com", "https://example.com/a/b", #"C:\notes\a#1.txt"#, "press Save", "Which one? example.com", ""] { #expect(Secrets.bare(same) == same) }
    }

    static func entry(_ request: String, _ results: [Outcome] = [.worked("Done.")], _ steps: [String] = ["x"], via: String = "typed") -> History.Entry {
        .init(app: "Shop", request: request, via: via, ai: "Apple Intelligence", outcomes: results, steps: steps, tokens: 3)
    }
    @Test func aPrivateRequestIsWrittenDownWithoutItsWords() {
        for e in [Self.entry("sign in with password swordfish"), Self.entry("sign in", [.worked("Typed “my pin is 4821”")]), Self.entry("sign in", [.worked("Done.")], ["Typing sk-abcdefgh12345678…"])] {
            let kept = e.fitToKeep()
            #expect(kept.request == "(not kept)" && kept.results.isEmpty && kept.steps.isEmpty && kept.tokens == 3 && kept.id == e.id && !kept.repeatable && kept.isWithoutWords)
        }
        let kept = Self.entry("open the shop", [.worked("Opened it.")], ["Opening https://shop.example/cart?session=1"]).fitToKeep()
        #expect(kept.request == "open the shop" && kept.steps == ["Opening https://shop.example/cart…"] && kept.results.count == 1 && kept.repeatable)
        // What it was asked with a part missing can't be asked again.
        let cut = Self.entry("open https://shop.example/cart?session=1", [.failed("I couldn't open https://shop.example/cart?session=1.")]).fitToKeep()
        #expect(cut.request == "open https://shop.example/cart…" && !cut.results[0].text.contains("session") && !cut.repeatable && !cut.isWithoutWords)
        // LordMouse's own words about a password field say nothing of it, in no language.
        var own = Self.entry("write my name there", [.failed("That's a password field. Please type it yourself.")])
        #expect(own.fitToKeep().request == "write my name there")
        own.results[0].text = "Das ist ein Passwortfeld. Bitte gib es selbst ein."; own.results[0].english = "That's a password field. Please type it yourself."
        #expect(own.fitToKeep().results.count == 1)
        // Live voice has a title of its own, which isn't a request.
        #expect(!Self.entry("Live voice", via: "live").repeatable)
        let hidden = Self.entry("open the bank").without(.privateWindow).fitToKeep()
        #expect(hidden.request.contains("private window") && hidden.results.isEmpty && hidden.app == "Shop")
    }

    @Test func historyKeepsNoSecretOnDisk() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("lordmouse-history-\(UUID().uuidString)/history.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let h = History(file: file)
        h.add(Self.entry("open https://me:pw@shop.example/cart?session=abcdef and pay")); h.add(Self.entry("log in with password swordfish")); h.add(Self.entry("open Notes"))
        let saved = try String(contentsOf: file, encoding: .utf8)
        #expect(!saved.contains("swordfish") && !saved.contains("abcdef") && !saved.contains("me:pw") && saved.contains("open Notes"))
        let again = History(file: file)
        #expect(again.entries.map(\.repeatable) == [true, false, false])
        // The AI looks up what has words.
        #expect(again.past("", for: .onDevice).components(separatedBy: "\n").count == 2)
        // A request that began before it was cleared can tell.
        let before = h.timesCleared
        h.delete(h.entries[0].id); #expect(h.timesCleared == before)
        h.clear(); #expect(h.timesCleared == before + 1 && h.entries.isEmpty)
    }

    @Test func anUnfinishedTaskWithASecretIsNotWrittenDown() {
        #expect(Unfinished(request: "sign in with password swordfish", app: "Shop").sifted == nil)
        #expect(Unfinished(request: "sign in", app: "Shop", steps: ["Typing my pin is 4821"]).sifted?.steps == ["…"])
        #expect(Unfinished(request: "pay", app: "Shop", steps: ["Opening https://shop.example/cart?session=1"]).sifted?.steps == ["Opening https://shop.example/cart…"])
    }

    /// Only what is surely private is left out of History: Arc's windows can't be told apart, and its requests stay.
    @Test func whatIsSurelyAPrivateWindow() {
        let yes = [("New Tab - Google Chrome (Incognito)", "com.google.Chrome"), ("Neuer Tab - Google Chrome (Inkognito)", "com.google.Chrome"), ("Bank — Private Browsing", "com.apple.Safari"), ("Shop", "org.torproject.torbrowser")]
        for (t, app) in yes { #expect(PrivateWindows.surely(t, app: app), "\(t)") }
        for (t, app) in [("Inbox - Google Chrome - Sam", "com.google.Chrome"), ("Inbox - Google Chrome", "com.google.Chrome"), ("Sign in", "com.google.Chrome"), ("Shop", "com.apple.Safari"), ("Shop", "company.thebrowser.Browser"), ("Notes", "com.apple.Notes")] { #expect(!PrivateWindows.surely(t, app: app), "\(t)") }
    }
}
