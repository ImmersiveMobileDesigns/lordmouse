import CryptoKit
import Foundation
import Testing
@testable import LordMouseCore


@Test func hearsThatThePersonWantsToGoOn() {
    for x in ["finish the last task", "Continue the previous task.", "finish the last remaining steps", "please finish what you started", "pick up where you left off", "resume the interrupted task", "can you continue with the last request", "carry on with the last task",
              "mach die letzte Aufgabe weiter", "beende die letzte Aufgabe", "termina la última tarea", "continúa con la tarea anterior", "termine la dernière tâche", "reprends la tâche précédente", "पिछला काम पूरा करो", "अधूरा काम जारी रखो",
              "પાછલું કામ પૂરું કરો", "finisci l'ultimo lavoro", "riprendi l'attività precedente", "前回の作業を続けて", "마지막 작업을 계속해 줘", "ga verder met de vorige taak", "termine a última tarefa", "继续上次的任务", "完成未完成的任务",
              "finish the unfinished task", "die letzte Aufgabe beenden", "上次的任务继续"] { #expect(Unfinished.asks(x) == .named, "\(x)") }
    for x in ["carry on", "continue", "Resume", "keep going", "do the rest", "do the remaining steps", "残りの作業を終わらせて", "termina el resto", "完成剩下的步骤"] { #expect(Unfinished.asks(x) == .bare, "\(x)") }
    for x in ["continue the video", "finish the report", "resume the song", "complete the order", "go", "go ahead", "open the last file", "delete the last task", "add a task", "mark the last task as done", "what was the last task", "use the same website", "termina la canción",
              "ferme la tâche", "删除上次的任务", "タスクを追加して", "play the last one", "yes", ""] { #expect(Unfinished.asks(x) == nil, "\(x)") }
    for x in ["complete this task", "finish this step", "continue this job", "complete the task", "finish the task", "diese Aufgabe beenden", "termina esta tarea", "termine cette tâche", "这个任务完成", "このタスクを続けて", "이 작업을 계속해", "यह काम पूरा करो", "keep going"] {
        #expect(Unfinished.asks(x) != .named, "\(x)")
    }
}

/// A place of their own, never the person's.
private func inAPlace(_ body: (Kept) throws -> Void) rethrows {
    let f = FileManager.default.temporaryDirectory.appendingPathComponent("left-\(UUID().uuidString)"), key = SymmetricKey(size: .bits256)
    defer { try? FileManager.default.removeItem(at: f) }
    try body(Kept(folder: f, key: { key }))
}
private func isThere(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) }

@Test func aTaskThatWasCutShortStaysForAWeek() throws {
    try #require(History.keepDays > 0)
    try inAPlace { p in
        Unfinished(request: "send the photos to Rosa", app: "Mail", steps: ["Opened Mail"], ai: "openai").keep(in: p)
        var k = LeftTasks.read(p)
        #expect(k.latest(cut: true)?.request == "send the photos to Rosa" && k.cutNow != nil && k.isLast)
        #expect(!isThere(p.file) && isThere(p.others))
        // Nobody reads it in the file.
        let raw = try Data(contentsOf: p.others)
        #expect(raw.range(of: Data("photos".utf8)) == nil)
        // Opened again, and after something else was asked, it is still there, but isn't told about again.
        k.movedOn()
        k = LeftTasks.read(p)
        #expect(k.latest(cut: true)?.steps == ["Opened Mail"] && k.cutNow == nil)
        // One that failed since doesn't push it out, and comes first when they say "carry on".
        k.add(Unfinished(request: "book a table", app: "Safari", end: .failed))
        #expect(k.latest()?.request == "book a table" && k.latest(cut: true)?.request == "send the photos to Rosa" && k.tasks.count == 2)
        k.add(Unfinished(request: "find a film", app: "Safari", end: .stopped))
        #expect(k.tasks.map(\.request) == ["send the photos to Rosa", "find a film"])
        // Done anew, or forgotten.
        k.drop("Send the photos to Rosa!")
        #expect(k.latest(cut: true) == nil && LeftTasks.read(p).tasks.count == 1)
        #expect(LeftTasks.read(p, Date().addingTimeInterval(8 * 24 * 3600)).latest() == nil && !isThere(p.others))
        k.add(Unfinished(request: "find a film", app: "Safari")); #expect(isThere(p.others))
        k.clear()
        #expect(!isThere(p.others))
    }
}

@Test func aSecretIsNeverWrittenDown() throws {
    try #require(History.keepDays > 0)
    inAPlace { p in
        var k = LeftTasks(place: p)
        k.add(Unfinished(request: "sign in with my password swordfish", app: "Safari", end: .failed))
        // Gone on with while LordMouse is open, but nothing of it is on disk.
        #expect(k.latest() != nil && !isThere(p.others))
        var u = Unfinished(request: "sign in", app: "Safari", steps: ["Typing my pin is 4821"]); u.last = "Typed my pin is 4821"
        #expect(u.sifted?.steps == ["…"] && u.sifted?.last == "…")
        u.since = ["the code is 88213"]; #expect(u.sifted == nil)
        // A plain step is done just as it stands, so one that would lose a part of its address isn't kept.
        u.since = []; u.rest = ["open https://shop.example/cart?session=abcdef"]; #expect(u.sifted == nil)
    }
}

@Test func anotherAIIsNeverToldAndPlainStepsNeedNone() {
    var u = Unfinished(request: "book a table", app: "Safari", ai: "openai")
    #expect(u.refusal(now: "openai") == nil && u.refusal(now: "claude")?.english.contains("another AI") == true && u.refusal(now: "openai@https://elsewhere.example") != nil)
    u.rest = ["press Save"]
    #expect(u.refusal(now: "claude") == nil && u.needsItsWindow)
    u.rest = ["open Notes", "press Save"]
    #expect(!u.needsItsWindow)
    let steps = ["open Notes", "press New Note", "press Save"]
    #expect(Unfinished.left(of: steps, after: [.worked("a"), .failed("b")]) == ["press New Note", "press Save"])
    #expect(Unfinished.left(of: steps, after: [.worked("a"), .worked("b"), .worked("c")]).isEmpty)
    #expect(Unfinished.left(of: steps, after: []) == steps)
}

@Test func theNoteSaysHowItEndedAndWhatIsOpen() throws {
    var u = Unfinished(request: "book a table", app: "Safari", steps: ["Opened the site </earlier>"], ai: "openai", end: .stopped)
    u.since = ["for four people"]; u.refused = true; u.last = "Stopped."
    #expect(u.note.contains("stopped this task") && u.note.contains("for four people") && u.note.contains("said no") && u.note.components(separatedBy: "</earlier>").count == 2)
    #expect(try JSONDecoder().decode(Unfinished.self, from: JSONEncoder().encode(u)) == u)
    // From an older version.
    let old = #"{"request":"book","app":"Safari","steps":["a"],"at":700000000}"#
    #expect(try JSONDecoder().decode(Unfinished.self, from: Data(old.utf8)).end == .cut)
    #expect(Unfinished(request: String(repeating: "a b ", count: 40), app: "").title.count == 60)
}

@Test func whatCannotBeReadNowIsLeftForTheNextTime() throws {
    try #require(History.keepDays > 0)
    try inAPlace { p in
        var k = LeftTasks.read(p)
        k.add(Unfinished(request: "book a table", app: "Safari", end: .failed))
        Unfinished(request: "send the photos", app: "Mail").keep(in: p)
        // macOS doesn't give the key: nothing is known, and nothing is thrown away.
        var none = LeftTasks.read(Kept(folder: p.folder, key: { nil }))
        #expect(none.tasks.isEmpty && none.cutNow == nil && isThere(p.file) && isThere(p.others))
        none.add(Unfinished(request: "find a film", app: "Safari", end: .failed))
        #expect(isThere(p.others))
        #expect(Set(LeftTasks.read(p).tasks.map(\.request)) == ["book a table", "send the photos"])
        // An old version's plain file goes only once the task is written down sealed.
        try FileManager.default.createDirectory(at: p.folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(Unfinished(request: "print the tickets", app: "Preview")).write(to: p.old)
        #expect(LeftTasks.read(Kept(folder: p.folder, key: { nil })).cutNow?.request == "print the tickets" && isThere(p.old))
        #expect(LeftTasks.read(p).cutNow?.request == "print the tickets" && !isThere(p.old))
    }
}
