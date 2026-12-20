import Foundation
import Security
import Testing
@testable import LordMouseCore

private func at(_ s: String) -> Date { try! Date(s, strategy: .iso8601) }
private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; c.locale = Locale(identifier: "en_US"); return c }

@Suite struct SettingsHelpTests {
    @Test func aScheduleSaysWhenItRunsNext() {
        // A Friday morning.
        let now = at("2026-12-25T08:00:00Z")
        let friday = Workflow.Schedule(repeats: .weekly, hour: 9, minute: 5, weekday: 6).nextWords(after: now, calendar: utc)
        #expect(friday.coming && friday.words.english.hasPrefix("Runs next on ") && friday.words.english.contains("25") && friday.words.english.contains("05") && !friday.words.english.contains("2026"))
        // The year is said when it isn't this one.
        let past = Workflow.Schedule(repeats: .weekly, hour: 9, minute: 0, weekday: 6).nextWords(after: at("2026-12-25T10:00:00Z"), calendar: utc)
        #expect(past.coming && past.words.english.contains("2027"))
    }
    @Test func aTimeThatHasPassedSaysSo() {
        let once = Workflow.Schedule(repeats: .once, hour: 9, minute: 0, day: at("2026-12-25T00:00:00Z"))
        #expect(once.nextWords(after: at("2026-12-25T08:00:00Z"), calendar: utc).coming)
        let gone = once.nextWords(after: at("2026-12-25T10:00:00Z"), calendar: utc)
        #expect(!gone.coming && gone.words.english == "That time has passed, so it won’t run. Choose a later one.")
        #expect(!Workflow.Schedule(repeats: .once, hour: 9, minute: 0).nextWords(after: at("2026-12-25T08:00:00Z"), calendar: utc).coming)      // no day
    }

    @Test func onlyModelsThatChatAreListed() {
        for m in ["gpt-6", "claude-opus-5-6", "llama3.2:latest", "openai/gpt-oss-120b", "models/gemini-3-pro", "default", "mistral-large"] { #expect(Cloud.canChat(m), "\(m)") }
        for m in ["whisper-large-v3", "canopylabs/orpheus-v1", "meta-llama/Llama-Guard-4", "gpt-4o-mini-TTS", "text-embedding-3-small", "omni-moderation-latest", "gpt-4o-transcribe", "dall-e-3", "gpt-image-1", "gpt-4o-audio-preview", "playai-dialog"] { #expect(!Cloud.canChat(m), "\(m)") }
    }
    @Test func theCheckSaysWhetherTheModelIsThere() {
        func says(_ m: String, _ list: [String] = ["a-1", "b-2"], _ p: Cloud.Provider = .openAI) -> String { Cloud.connected(m, among: list, p).english }
        #expect(says("a-1") == "Connected. a-1 is ready.")
        #expect(says(" A-1 ") == "Connected. A-1 is ready.")
        #expect(says("c-3") == "Connected, but “c-3” isn’t one of this key’s 2 models. Press Choose to pick one.")
        #expect(says("") == "Connected. Press Choose to pick one of the 2 models.")
        #expect(says("c-3", []) == "Connected." && says("", []) == "Connected.")
        // A plan's own choice, and names Claude Code takes without listing them.
        #expect(says("default", ["default", "gpt-6"], .codex) == "Connected." && says("claude-opus-5-6", ["default", "opus"], .claudeCode) == "Connected.")
        #expect(says("opus", ["default", "opus"], .claudeCode) == "Connected. opus is ready.")
        // Left out of the list by us, not by the provider.
        #expect(says("my-image-model") == "Connected.")
    }
    @Test func aShortNameForAModelIsThatModel() {
        #expect(Cloud.lists(["llama3.2:latest"], "llama3.2") && Cloud.lists(["models/gemini-3-pro"], "gemini-3-pro"))
        #expect(Cloud.lists(["claude-haiku-5-5-20251001"], "claude-haiku-5-5") && Cloud.lists(["openai/gpt-6"], "openai/gpt-6:nitro"))
        #expect(!Cloud.lists(["gpt-6-mini"], "gpt-6") && !Cloud.lists(["llama3.2:latest"], "llama3") && !Cloud.lists(["llama3:latest"], "llama3:70b"))
    }

    @Test func whatIsMissingComesInTheOrderOfTheSteps() {
        func first(_ installed: Bool = true, needsKey: Bool = true, _ key: String = "k", _ model: String = "m", _ address: String = "a") -> Preferences.Missing? {
            .first(installed: installed, needsKey: needsKey, key: key, model: model, address: address)
        }
        #expect(first() == nil && first(needsKey: false, "") == nil)
        #expect(first(false, "", "", "") == .program && first(true, "", "", "") == .key && first(true, "k", "", "") == .model && first(true, "k", "m", "") == .address)
        #expect(Preferences.missing(.onDevice) == nil)
    }

    // Each note has its own box.
    @Test func whatWasRememberedMeanwhileStaysAndWhatWasDeletedGoes() {
        let one = Memory.Note(text: "one"), two = Memory.Note(text: "two", app: "com.apple.mail", appName: "Mail"), new = Memory.Note(text: "new by voice")
        let got = Memory.changed([one, two, new], two.id, to: " typed ")
        #expect(got.map(\.text) == ["one", "typed", "new by voice"])
        #expect(got[1].app == "com.apple.mail" && got[1].id == two.id && got[1].date == two.date)
        #expect(Memory.changed([one, new], two.id, to: "typed") == [one, new])      // forgotten meanwhile: it doesn't come back
        #expect(Memory.changed([one], one.id, to: "  \n") == [one])
    }

    @Test func fewerDaysAskOnlyWhenSomethingGoes() {
        let now = at("2026-12-25T08:00:00Z"), old = now.addingTimeInterval(-3 * 86400)
        #expect(Keeping.deletes(days: 1, oldest: old, now: now) && !Keeping.deletes(days: 7, oldest: old, now: now))
        #expect(Keeping.deletes(days: 0, oldest: now, now: now) && !Keeping.deletes(days: 0, oldest: nil, now: now) && !Keeping.deletes(days: 1, oldest: nil, now: now))
    }
    @Test func screenMemoryKnowsItsOldest() {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("lordmouse-oldest-\(UUID())"), r = Recall(home: f, keys: .pretend())
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        defer { r.clear(); try? FileManager.default.removeItem(at: f) }
        #expect(r.oldest == nil)
        r.add("Something from a while ago.", title: "Old", app: "Notes", at: at("2026-12-20T08:00:00Z")); r.add("Something new.", title: "New", app: "Notes", at: at("2026-12-25T08:00:00Z"))
        #expect(r.oldest == at("2026-12-20T08:00:00Z"))
    }
}

/// Stands in for the keychain: nothing here touches the real one.
private final class Locker: @unchecked Sendable {
    var saved: String?, says: OSStatus?, asked: [String] = []
    var vault: Keys.Vault {
        @Sendable func text(_ q: [String: Any]) -> String? { (q[kSecValueData as String] as? Data).map { String(decoding: $0, as: UTF8.self) } }
        return Keys.Vault(update: { [self] _, new in asked.append("update"); if let says { return says }; if saved == nil { return errSecItemNotFound }; saved = text(new); return errSecSuccess },
                          add: { [self] q in asked.append("add"); if let says { return says }; saved = text(q); return errSecSuccess },
                          delete: { [self] _ in asked.append("delete"); if let says { return says }; defer { saved = nil }; return saved == nil ? errSecItemNotFound : errSecSuccess })
    }
}

@Suite struct KeySavingTests {
    @Test func aNewKeyGoesOverTheOldOne() {
        let l = Locker()
        Keys.$vault.withValue(l.vault) {
            #expect(Keys.set(" first\n", for: .openAI) && l.saved == "first" && l.asked == ["update", "add"])
            #expect(Keys.set("second", for: .openAI) && l.saved == "second" && l.asked == ["update", "add", "update"])
        }
    }
    @Test func aLockedKeychainKeepsTheOldKeyAndSaysSo() {
        let l = Locker(); l.saved = "old"; l.says = errSecInteractionNotAllowed
        Keys.$vault.withValue(l.vault) {
            #expect(!Keys.set("new", for: .openAI) && l.saved == "old" && l.asked == ["update"])
            #expect(!Keys.set("", for: .openAI) && l.saved == "old")
        }
    }
    @Test func removingOneThatIsNotThereIsFine() {
        let l = Locker()
        Keys.$vault.withValue(l.vault) { #expect(Keys.set("", for: .openAI) && l.asked == ["delete"]) }
    }
}
