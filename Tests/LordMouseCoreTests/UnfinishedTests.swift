import CryptoKit
import Foundation
import Testing
@testable import LordMouseCore

/// A task that was cut off: what is kept of it, how, and that nothing is done a second time without asking.
@Suite(.asksAsUsual) struct CutOffTasks {
    typealias P = Pretend
    private func place(_ key: SymmetricKey? = SymmetricKey(size: .bits256)) -> Kept {
        Kept(folder: FileManager.default.temporaryDirectory.appendingPathComponent("lordmouse-kept-" + UUID().uuidString), key: { key })
    }

    @Test func itIsKeptSealedAndTakenOnce() throws {
        let k = place(); defer { try? FileManager.default.removeItem(at: k.folder) }
        var u = Unfinished(request: "send the harvest report", app: "Mail", steps: ["Pressed Attach"])
        u.plan = [.init(text: "attach it", done: true), .init(text: "send it")]; u.files = ["Downloads/report.pdf"]; u.page = "https://mail.example/c/12"
        u.guide = true; u.said = "the one from May"; u.doing = Once(does: "press", name: "Send", sends: true)
        u.keep(in: k)
        let raw = try Data(contentsOf: k.file)
        #expect(raw.range(of: Data("harvest".utf8)) == nil && raw.range(of: Data("Mail".utf8)) == nil)
        #expect(try FileManager.default.attributesOfItem(atPath: k.file.path)[.posixPermissions] as? Int == 0o600)
        #expect(LeftTasks.read(k).cutNow == u && LeftTasks.read(k).cutNow == nil)
        // After a week, damaged, or sealed with another key it is no task, and it is gone.
        u.keep(in: k); #expect(LeftTasks.read(k, Date().addingTimeInterval(8 * 24 * 3600)).cutNow == nil)
        for bad in [Data(), Data("{oops".utf8), Data(count: 300)] { try bad.write(to: k.file); #expect(LeftTasks.read(k).cutNow == nil && !FileManager.default.fileExists(atPath: k.file.path)) }
        u.keep(in: k); #expect(LeftTasks.read(Kept(folder: k.folder, key: { SymmetricKey(size: .bits256) })).cutNow == nil)
        // Without a key nothing is written, and what was there goes: it would say that a step to come wasn't begun.
        u.keep(in: k); u.keep(in: Kept(folder: k.folder, key: { nil })); #expect(!FileManager.default.fileExists(atPath: k.file.path))
    }

    @Test func oneFromBeforeIsReadOnceInPlainWords() throws {
        let k = place(); defer { try? FileManager.default.removeItem(at: k.folder) }
        try FileManager.default.createDirectory(at: k.folder, withIntermediateDirectories: true)
        try Data(#"{"request":"open the shop","app":"Safari","steps":["Opened Safari"],"at":\#(Date().timeIntervalSinceReferenceDate),"later":[1,2]}"#.utf8).write(to: k.old)
        let u = LeftTasks.read(k).cutNow
        #expect(u?.request == "open the shop" && u?.steps == ["Opened Safari"] && u?.unsure.isEmpty == true && !FileManager.default.fileExists(atPath: k.old.path))
    }

    @Test func nothingSecretIsWrittenDown() {
        let k = place(); defer { try? FileManager.default.removeItem(at: k.folder) }
        for s in ["type my pin is 4821", "the code is 88213", "sign in with password swordfish", "use sk-abcdefgh12345678"] {
            Unfinished(request: "sign in to the shop", app: "Safari").keep(in: k)
            Unfinished(request: s, app: "Safari").keep(in: k)
            #expect(LeftTasks.read(k).cutNow == nil, "\(s)")
        }
        var u = Unfinished(request: "open https://me:pw@shop.example/cart?session=abcdef and pay", app: "Safari", steps: ["Pressed Forgot password?", "Pressed Next"])
        u.page = "https://shop.example/cart?session=abcdef"; u.files = ["Downloads/1703412345678.jpg", "Downloads/garden.jpg"]; u.plan = [.init(text: "open https://shop.example/cart#abcdef")]
        let t = u.sifted!
        #expect(t.request == "open https://shop.example/cart… and pay" && t.steps == ["…", "Pressed Next"] && t.page == "https://shop.example/cart…")
        #expect(t.files == ["Downloads/garden.jpg"] && t.plan[0].text == "open https://shop.example/cart…")
    }

    @Test func aSecretIsKnownAndOrdinaryWordsAreNot() {
        for x in ["mein Passwort ist swordfish", "la contraseña es swordfish", "mot de passe swordfish", "パスワードは swordfish", "密码 swordfish", "비밀번호는 swordfish", "parol swordfish", "geslo je swordfish", "암호는 swordfish",
                  "use sk-made-up-key-123456", "ghp_abcdefgh1234567890", "github_pat_11ABC", "AKIAABCDEFGHIJKLMNOP", "xoxb-1234-abcd", "el código es 48213", "验证码 48213", "認証コードは 48213",
                  "4111 1111 1111 1111", "4111-1111-1111-1111", "my number is 2345 6789 0123", "my pin is 1440"] { #expect(Secret.isIn(x), "\(x)") }
        for x in ["cherche les paroles de la chanson", "scrivi una parola", "pin the note to the top", "ask-me-anything about risk-assessment", "open the QR code page", "task-management tools", "the taxi to 12 High Street",
                  "is the shop gesloten", "암호화폐 시세 보여줘", "1440", "+91 98765 43210", "call 0049 170 1234567", "919876543210", "2026 1224"] { #expect(!Secret.isIn(x), "\(x)") }
    }

    @Test func aStepLikeTheUnsureOneIsAskedAboutToo() {
        let a = Agent(Cloud(.init(provider: .onDevice, model: "")))
        a.controls = [1: Control(role: "Button", label: "Send"), 2: Control(role: "Button", label: "Send #2"), 3: Control(role: "MenuItem", label: "Message > Send"), 4: Control(role: "Button", label: "Submit"), 5: Control(role: "TextField", label: "Message"), 6: Control(role: "Button", label: Screen.noName + " by Subject")]
        func once(_ name: String, _ input: [String: Any]) -> Once { a.onceOnly(.init(id: "", name: name, input: input), risky: true)! }
        let send = once("press", ["id": 1])
        for now in [once("press", ["id": 2]), once("press", ["id": 3]), once("press", ["id": 4]), once("press", ["id": 6]), once("keys", ["keys": "return"]), once("keys", ["keys": "cmd+return"]), once("type", ["id": 5, "submit": true, "text": "hi"]), once("click", ["x": 300, "y": 200]), once("email", ["to": "x"])] {
            #expect(now.couldBe(send) && send.couldBe(now), "\(now)")
        }
        for now in [once("keys", ["keys": "delete"]), once("paste", ["id": 5, "text": "hi"]), once("drag", ["from": 1, "to": 4])] { #expect(!now.couldBe(send) && now.couldBe(now), "\(now)") }
        // What does no harm twice isn't asked about at all, and nothing that is typed is in it.
        #expect(a.onceOnly(.init(id: "", name: "scroll", input: ["direction": "down"]), risky: false) == nil && a.onceOnly(.init(id: "", name: "press", input: ["id": 5]), risky: false) == nil)
        #expect(!"\(once("type", ["id": 5, "submit": true, "text": "my secret"]))".contains("secret"))
        // The very same step first.
        #expect(send.like([once("press", ["id": 4]), send]) == send)
    }

    /// Runs a task that goes on with one that was cut off while Send was pressed.
    private func goOn(_ yes: Bool, _ steps: [Pretend.Call]) async -> (P, [Agent.Progress]) {
        let p = P([[Control(role: "Button", label: "Send"), Control(role: "Button", label: "Attach")]]) { n in n < steps.count ? P.reply(steps[n]) : P.reply(P.finish("That is all.")) }
        var u = Unfinished(request: "send it to Rosa", app: "Mail")
        u.plan = [.init(text: "attach it", done: true), .init(text: "send it")]; u.doing = Once(does: "press", name: "Send", sends: true)
        nonisolated(unsafe) var told: [Agent.Progress] = []
        p.agent.carriesOn = u; p.agent.earlier = u.note; p.agent.onProgress = { told.append($0) }
        p.agent.confirm = { q in p.questions.append(q.said.english); return q.said.english.hasPrefix("Do this now") ? yes : true }
        _ = await p.run(u.request)
        return (p, told)
    }

    @Test func aStepThatMayHaveHappenedIsAskedAboutBeforeItIsDoneAgain() async {
        let send: Pretend.Call = ("press", ["id": 1])
        let (yes, told) = await goOn(true, [("press", ["id": 2]), send, send])
        // Attach isn't asked about, Send is, and a yes settles it.
        #expect(yes.questions.filter { $0 == "Do this now, though it may be done already" }.count == 1 && yes.pressed == ["Attach", "Send", "Send"])
        #expect(yes.told(0).contains("Nobody knows whether this happened: Press Send") && yes.told(0).contains("1. attach it (done)") && yes.told(0).contains("2. send it (open)"))
        // It was told before Send that it was begun, not while the question about it was open, and after it that it is over.
        #expect(told.contains { $0.doing?.name == "Send" } && told.last?.doing == nil && told.last?.unsure.isEmpty == true)
        let begun = told.map { $0.doing != nil }
        #expect(begun.filter { $0 }.count == 4, "each time before the question about Send itself, and after its yes")
        let (no, after) = await goOn(false, [send, send])
        #expect(no.pressed.isEmpty && no.questions.count == 2 && no.told(1).contains("said not to do this now") && after.last?.unsure.count == 1)
    }

    @Test func aTaskCutOffTwiceStillKnowsBothSteps() {
        var u = Unfinished(request: "pay and send", app: "Safari")
        u.unsure = [Once(does: "press", name: "Pay", sends: true)]; u.doing = Once(does: "press", name: "Send", sends: true); u.said = "the blue one"
        let next = u.cutAgain
        #expect(next.unsure.map(\.name) == ["Pay", "Send"] && next.doing == nil && next.said == "the blue one")
    }
}
