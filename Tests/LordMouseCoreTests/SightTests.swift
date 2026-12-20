import AppKit
import Testing
@testable import LordMouseCore

/// Every picture here is drawn by the test itself. None is of the screen, and nothing is really clicked.
private struct Drawn { let look: Eyes.Look, places: [CGRect] }
private let window = CGRect(x: 140, y: 90, width: 900, height: 600)

/// Words as buttons in a window, from left to right, `across` in a row.
private func drawn(_ words: [String], size: CGFloat = 15, dark: Bool = false, scale: CGFloat = 2, in window: CGRect = window, across: Int = 3, apart: CGSize = CGSize(width: 280, height: 120), boxes: Bool = true) -> Drawn {
    let c = CGContext(data: nil, width: Int(window.width * scale), height: Int(window.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
    c.scaleBy(x: scale, y: scale)
    c.setFillColor(CGColor(gray: dark ? 0.12 : 0.96, alpha: 1)); c.fill(CGRect(origin: .zero, size: window.size))
    var places: [CGRect] = []
    for (i, w) in words.enumerated() {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: w, attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: dark ? NSColor.white : .black]))
        let b = CTLineGetBoundsWithOptions(line, []), x = 40 + CGFloat(i % across) * apart.width, y = 40 + CGFloat(i / across) * apart.height, base = window.height - y - b.height
        c.setFillColor(CGColor(gray: dark ? 0.26 : 0.84, alpha: 1)); if boxes { c.fill(CGRect(x: x - 10, y: base - 10, width: b.width + 20, height: b.height + 14)) }
        c.textPosition = CGPoint(x: x, y: base); CTLineDraw(line, c)
        places.append(CGRect(x: window.minX + x, y: window.minY + y, width: b.width, height: b.height))
    }
    return Drawn(look: Eyes.Look(image: c.makeImage()!, frame: window), places: places)
}

/// What a test sees happen. `pictures` counts how often a picture was taken.
private final class Notes: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    var asked: [Engine.Question] = [], pressed: [Control] = [], numbers: [Control] = [], steps: [String] = [], offered: [[String]] = []
    var pictures: Int { lock.withLock { n } }
    func picture<T>(_ f: () -> T) -> T { lock.withLock { n += 1 }; return f() }
}

/// What the pretended mouse did.
final class Clicks: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [(CGPoint, CGPoint?)] = []
    var all: [(CGPoint, CGPoint?)] { lock.withLock { list } }
    func add(_ a: CGPoint, _ b: CGPoint?) { lock.withLock { list.append((a, b)) } }
    func clear() { lock.withLock { list = [] } }
}

/// An engine that reads this instead of the screen. `yes`: what the person answers.
private func engine(_ notes: Notes, yes: Bool = true, ai: Bool = false) -> Engine {
    let e = Engine()
    e.sees = true
    e.confirm = { q in notes.asked.append(q); return yes }
    e.onNumbers = { notes.numbers = $0 }
    e.onStep = { s, _ in notes.steps.append(s.english) }
    e.problem = { ai ? nil : Said("There's no AI in this test.") }
    e.choose = { _, _, _ in nil }
    e.hands = { c, _, _ in notes.pressed.append(c); return .worked("Clicked \(c.named)") }
    return e
}
private func showing<T>(_ d: Drawn, _ notes: Notes, app: String? = nil, typing: Bool = false, _ body: () async throws -> T) async rethrows -> T {
    try await Eyes.$pretend.withValue(.init(app: app, typing: typing, picture: { notes.picture { d.look } }), operation: body)
}
private func word(_ text: String, sure: Bool = true, others: [String] = [], whole: String? = nil) -> Control {
    Sight.control(.init(text: text, others: others, sure: sure, frame: CGRect(x: 200, y: 200, width: 60, height: 16), whole: whole), window: window)
}

private struct Menu { let language: String, script: Sight.Script, words: [String], asks: [String] }
private let menus = [
    Menu(language: "English", script: .latin, words: ["New Game", "Load Game", "Settings", "Delete Save", "Brush size", "Quit"],
         asks: ["press New Game", "click on Load Game", "Settings", "click Delete Save", "Brush size", "press Quit"]),
    Menu(language: "German", script: .latin, words: ["Neues Spiel", "Spiel laden", "Einstellungen", "Spielstand löschen", "Pinselgröße", "Beenden"],
         asks: ["drück Neues Spiel", "klick auf Spiel laden", "Einstellungen", "klick auf Spielstand löschen", "Pinselgröße", "drücke Beenden"]),
    Menu(language: "Hindi", script: .hindi, words: ["नया खेल", "खेल लोड करें", "सेटिंग्स", "बंद करें", "निर्यात करें", "ब्रश का आकार"],
         asks: ["नया खेल दबाओ", "खेल लोड करें", "सेटिंग्स दबाओ", "बंद करें", "निर्यात करें", "ब्रश का आकार"]),
    Menu(language: "Japanese", script: .japanese, words: ["新しいゲーム", "ゲームを読み込む", "設定", "データを削除", "ブラシサイズ", "終了"],
         asks: ["新しいゲームを押して", "ゲームを読み込む", "設定をクリックして", "データを削除", "ブラシサイズ", "終了を押して"]),
    Menu(language: "Korean", script: .korean, words: ["새 게임", "게임 불러오기", "설정", "저장 삭제", "브러시 크기", "종료"],
         asks: ["새 게임 눌러 줘", "게임 불러오기", "설정 눌러 줘", "저장 삭제", "브러시 크기", "종료"]),
    Menu(language: "Chinese", script: .han, words: ["新游戏", "载入游戏", "设置", "删除存档", "画笔大小", "退出"],
         asks: ["点击新游戏", "载入游戏", "点击设置", "删除存档", "画笔大小", "退出"]),
]

/// The right place for every word, small and large, dark on light and light on dark.
@Test(arguments: [(CGFloat(13), false), (15, true), (28, false)]) func wordsAreFoundWhereTheyWereDrawn(_ size: CGFloat, _ dark: Bool) async throws {
    // macOS before Hindi: nothing to check.
    for m in menus where m.script.works {
        let d = drawn(m.words, size: size, dark: dark)
        var read: [Sight.Script: [Sight.Word]] = [:]
        for (i, ask) in m.asks.enumerated() {
            var hits: [Sight.Word] = []
            for s in Sight.scripts(for: ask) where hits.isEmpty {
                if read[s] == nil { read[s] = try await Sight.read(d.look, s) }
                hits = Sight.find(ask, in: read[s]!)
            }
            let at = hits.first.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? .zero
            #expect(hits.count == 1 && d.places[i].insetBy(dx: d.places[i].width * 0.2, dy: 0).contains(at), "\(m.language) \(size): “\(ask)” gave \(hits.map(\.text)) at \(at), drawn at \(d.places[i])")
        }
    }
}

@Test func theseLanguagesCanBeReadHere() {
    #expect(Sight.Script.latin.works && Sight.Script.han.works)
    // Which version of macOS reads Hindi isn't the same everywhere, so it is asked.
    #expect(Sight.Script.hindi.works == Sight.supported.contains { $0.hasPrefix("hi") } && Sight.Script.japanese.works)
    // The writing of the request comes first. A Hindi sentence may still name an English button.
    #expect(Sight.Script.inside("New Game दबाओ") == [.latin, .hindi] && Sight.Script.inside("설정 열기") == [.korean] && Sight.Script.inside("12") == [])
    #expect(Sight.scripts(for: "設定を押して").prefix(2) == [.japanese, .han] && Sight.scripts(for: "設定を押して").contains(.latin) && Sight.scripts(for: "设置").first == .han && Sight.scripts(for: "Quit").contains(.latin))
}

/// Text recognition gives words side by side as one line, like "New Game Load Game Quit". A click in the middle of that would hit the wrong one.
@Test func wordsSideBySideStaySeparate() async throws {
    for (names, script) in [(["New Game", "Load Game", "Quit Game"], Sight.Script.latin), (["新しい", "読み込む", "終了"], .japanese)] {
        for boxes in [true, false] {
            let d = drawn(names, apart: CGSize(width: 96, height: 60), boxes: boxes), words = try await Sight.read(d.look, script)
            #expect(words.map(\.text) == names, "\(boxes)")
            for (w, p) in zip(words, d.places) { #expect(p.insetBy(dx: p.width * 0.2, dy: 0).contains(CGPoint(x: w.frame.midX, y: w.frame.midY)), "\(w.text)") }
        }
    }
    // Two words of one name stay together.
    #expect(try await Sight.read(drawn(["Export as PNG"], size: 28, boxes: false).look, .latin).map(\.text) == ["Export as PNG"])
}

private let names: [String] = {
    let first = ["New", "Load", "Save", "Delete", "Export", "Import", "Open", "Close", "Rotate", "Mirror", "Paint", "Erase", "Zoom", "Reset", "Share", "Print", "Record", "Mute", "Unlock", "Repair"]
    let second = ["Game", "Layer", "Level", "Sound", "Brush", "Map", "Screen", "Player", "Shadow", "Colour", "Village", "Bridge", "Signal", "Folder", "Window"]
    return (0..<300).map { first[$0 % 20] + " " + second[($0 / 20 + $0) % 15] }
}()
private func right(_ d: Drawn, _ names: [String], _ words: [Sight.Word]) -> Int {
    zip(names, d.places).filter { n, p in words.contains { $0.text == n && p.insetBy(dx: p.width * 0.2, dy: 0).contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) } }.count
}

/// Small text in a full window, read in parts.
@Test func aBusyWindowIsReadInFull() async throws {
    let d = drawn(names, size: 11, dark: true, in: CGRect(x: 0, y: 0, width: 1440, height: 900), across: 10, apart: CGSize(width: 138, height: 28)), words = try await Sight.read(d.look, .latin)
    #expect(right(d, names, words) >= 294, "\(right(d, names, words)) of 300")
}

/// With a last row that is cut off at the edge, as in any list that scrolls, Apple's text recognition takes the whole picture for
/// upside down and loses nearly every word (macOS 27.3).
@Test func aCutOffLastRowDoesNotCostTheOthers() async throws {
    let some = Array(names.prefix(36)), d = drawn(some, size: 13, dark: true, in: CGRect(x: 0, y: 0, width: 800, height: 500), across: 4, apart: CGSize(width: 190, height: 56.1))
    let words = try await Sight.read(d.look, .latin)
    #expect(right(d, Array(some.prefix(32)), words) == 32, "\(words.map(\.text))")
}

/// The very first reading can take most of a minute. Stop doesn't wait for it.
@Test func stopDoesNotWaitForTheReading() async throws {
    let look = drawn(names, size: 11, in: CGRect(x: 0, y: 0, width: 1440, height: 900), across: 10, apart: CGSize(width: 138, height: 28)).look
    // One that never comes to an end by itself, as far as this one can tell.
    let ends = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var gaveUp = false
    Sight.queue.async { gaveUp = ends.wait(timeout: .now() + 20) == .timedOut }
    let reading = Task { try await Sight.read(look, .latin) }
    try await Task.sleep(for: .milliseconds(20))
    reading.cancel()
    await #expect(throws: CancellationError.self) { _ = try await reading.value }
    ends.signal()
    Sight.queue.sync {}
    #expect(!gaveUp)
}

/// What really is upside down isn't read as something else.
@Test func upsideDownTextIsNotRead() async throws {
    let d = drawn(["New Game", "Load Game", "Quit"]), w = d.look.image.width, h = d.look.image.height
    let c = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue))
    c.translateBy(x: CGFloat(w), y: CGFloat(h)); c.rotate(by: .pi); c.draw(d.look.image, in: CGRect(x: 0, y: 0, width: w, height: h))
    #expect(try await Sight.read(.init(image: #require(c.makeImage()), frame: window), .latin).map(\.text) == [])
}

@Test func aWordInALongerTextIsFoundInItsPart() {
    let line = Sight.Word(text: "Load Game (12 saved)", frame: CGRect(x: 100, y: 100, width: 200, height: 16))
    let hit = Sight.find("press Load Game", in: [line])
    #expect(hit.map(\.text) == ["Load Game"] && hit[0].whole == line.text && hit[0].frame.maxX < 220)
    // A text that is only this comes first.
    #expect(Sight.find("press Load Game", in: [line, .init(text: "Load Game", frame: CGRect(x: 0, y: 0, width: 80, height: 16))]).map(\.whole) == [nil])
    #expect(Sight.find("press Save", in: [line]).isEmpty)
}

@Test func bigPicturesAreReadInPartsThatOverlap() {
    #expect(Sight.parts(CGRect(x: 0, y: 0, width: 1200, height: 900)).count == 1)
    let all = Sight.parts(CGRect(x: 0, y: 0, width: 5120, height: 2880))
    #expect(all.map(\.maxX).max() == 5120 && all.map(\.maxY).max() == 2880 && all.allSatisfy { $0.width <= 1600 && $0.height <= 1000 })
    for x in stride(from: 0, to: 5000, by: 50) { #expect(all.contains { $0.minX <= CGFloat(x) && $0.maxX >= CGFloat(x) + 110 }) }
}

@Test func anAppThatNamesItsThingsIsNotBlank() {
    let w = CGRect(x: 0, y: 0, width: 1200, height: 800)
    func b(_ l: String, _ f: CGRect, _ role: String = "Button") -> Control { Control(role: role, label: l, frame: f) }
    #expect(Sight.isBlank([], window: w))
    // A remote desktop: a toolbar, and one big picture with a name.
    #expect(Sight.isBlank([b("Disconnect", CGRect(x: 0, y: 0, width: 200, height: 40)), b("Office PC", w, "Image"), b(Screen.redButton, CGRect(x: 0, y: 0, width: 14, height: 14))], window: w))
    #expect(!Sight.isBlank((0..<12).map { b("Row \($0)", CGRect(x: 0, y: CGFloat($0) * 66, width: 1200, height: 60), "Row") }, window: w))
    #expect(!Sight.isBlank([b("Document", w, "TextArea")], window: w))
}

/// Cyrillic and Greek look-alikes would slip past every rule about risky words.
@Test func lookAlikeLettersBecomePlainOnes() {
    #expect(Sight.plainLetters("Рау") == "Pay" && Sight.plainLetters("Маp") == "Map" && Sight.plainLetters("ＯＫ") == "OK")
    #expect(Risk.reason(Sight.control(.init(text: Sight.plainLetters("Рау now"), frame: window), window: window), request: "") == "pay")
}

// MARK: - with the engine, the rules and the clicking

/// In PolicyTests because they depend on when LordMouse asks and on the blocked apps, which other tests there change for a moment.
extension PolicyTests {
    private func at<T>(_ ask: Policy.Ask, _ body: () async throws -> T) async rethrows -> T {
        let was = Preferences.ask
        Preferences.ask = ask; defer { Preferences.ask = was }
        return try await body()
    }

    @Test func aWordInAPictureIsClickedAfterAYes() async {
        for yes in [true, false] {
            let n = Notes(), d = drawn(menus[0].words), e = engine(n, yes: yes)
            let o = await showing(d, n) { await e.perform("click Load Game", pid: -1, controls: []).0 }
            #expect(n.asked.count == 1 && n.asked[0].said.english == "Click Load Game" && n.asked[0].risky && n.asked[0].detail?.isEmpty == false && d.places[1].intersects(n.asked[0].frame))
            #expect(n.pictures == 1 && o.ok == yes && n.pressed.map(\.label) == (yes ? ["Load Game"] : []))
        }
    }

    @Test func doubleAndRightClicksWorkTheSameWay() async {
        let n = Notes(), d = drawn(menus[0].words), e = engine(n)
        _ = await showing(d, n) { await e.perform("double-click Brush size", pid: -1, controls: []) }
        _ = await showing(d, n) { await e.perform("right-click Brush size", pid: -1, controls: []) }
        #expect(n.asked.map(\.said.english) == ["Double-click Brush size", "Right-click Brush size"] && n.pressed.count == 2)
    }

    /// What the app names itself always comes first, and then there is no picture at all.
    @Test func aNamedControlComesFirst() async {
        let n = Notes(), d = drawn(menus[0].words), e = engine(n)
        let o = await showing(d, n) { await e.perform("press Load Game", pid: -1, controls: [Control(role: "Button", label: "Load Game", frame: CGRect(x: 0, y: 0, width: 50, height: 20))]).0 }
        #expect(o.ok && n.pictures == 0 && n.asked.isEmpty && n.pressed.count == 1 && n.pressed[0].seen == nil)
    }

    @Test func nothingIsReadWhileTheSettingIsOff() async {
        let n = Notes(), d = drawn(menus[0].words), e = engine(n)
        e.sees = false
        let o = await showing(d, n) { await e.perform("press Load Game", pid: -1, controls: []).0 }
        #expect(!o.ok && n.pictures == 0 && n.asked.isEmpty && n.pressed.isEmpty)
        // It says how to turn it on, or what macOS still needs.
        #expect(Engine.hint("Load Game", sees: false, wanted: false)?.english.contains("Read words in pictures") == true)
        #expect(Engine.hint("Load Game", sees: false, wanted: true)?.english.contains("Screen & System Audio Recording") == true)
        #expect(Engine.hint("Load Game", sees: true, wanted: true) == nil)
    }

    @Test func noPictureOfPasswordAppsOrWhileAPasswordIsTyped() async {
        for (app, typing) in [(Policy.passwordApps.first, false), ("com.example.game", true)] {
            let n = Notes(), d = drawn(menus[0].words), e = engine(n)
            let o = await showing(d, n, app: app, typing: typing) { await e.perform("press Load Game", pid: -1, controls: []).0 }
            #expect(!o.ok && n.pictures == 0 && n.pressed.isEmpty && o.english.contains("No picture"), "\(o.english)")
            #expect(await showing(d, n, app: app, typing: typing) { await Eyes.look(-1) } == nil && n.pictures == 0)
        }
    }

    /// Finder stands for an app the person blocked. It is only asked for its name.
    @Test func noPictureOfABlockedApp() async throws {
        let finder = try #require(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier)
        let was = Preferences.blockedApps
        Preferences.blockedApps = ["com.apple.finder"]; defer { Preferences.blockedApps = was }
        let n = Notes(), d = drawn(menus[0].words), e = engine(n)
        await showing(d, n) {
            #expect(await !e.perform("press Load Game", pid: finder, controls: []).0.ok)
            #expect(await Eyes.look(finder) == nil)
        }
        #expect(n.pictures == 0 && n.asked.isEmpty && n.pressed.isEmpty)
    }

    @Test func riskyWordsGoThroughTheSameRulesInEveryLanguage() async {
        for (text, ask, script) in [("Delete Save", "press Delete Save", Sight.Script.latin), ("Spielstand löschen", "klick auf Spielstand löschen", .latin), ("हटाएँ", "हटाएँ", .hindi), ("データを削除", "データを削除", .japanese)] where script.works {
            let n = Notes(), d = drawn([text, "Map"]), e = engine(n, yes: false)
            _ = await showing(d, n) { await e.perform(ask, pid: -1, controls: []) }
            #expect(n.asked.count == 1 && n.asked[0].risky && n.pressed.isEmpty, "\(text)")
            #expect(Risk.reason(word(text), request: ask) != nil, "\(text)")
        }
        // Never clicked at all, with or without a yes.
        let n = Notes(), e = engine(n)
        #expect(await !e.act(word("Force Quit"), step: "press Force Quit", pid: -1, how: "").0.ok && n.asked.isEmpty && n.pressed.isEmpty)
    }

    /// "Never, except paying": a clear harmless word is clicked at once, as an AI's clicks by position are today.
    @Test func atNeverItStillAsksForMoneyAndForWhatItIsNotSureOf() async {
        await at(.never) {
            for (c, asks) in [(word("Load Game"), false), (word("Pay now"), true), (word("Bezahlen"), true), (word("Load Game", sure: false), true),
                              (word("Pav now", others: ["Pay now"]), true), (word("Quit", whole: "Don't Quit"), false)] {
                let n = Notes(), e = engine(n)
                _ = await e.act(c, step: "press it", pid: -1, how: "")
                #expect((n.asked.count == 1) == asks && n.pressed.count == 1, "\(c.label)")
            }
        }
        await at(.everything) { let n = Notes(), e = engine(n, yes: false); _ = await e.act(word("Load Game"), step: "", pid: -1, how: ""); #expect(n.asked.count == 1 && n.pressed.isEmpty) }
    }

    /// Its other readings and the whole text count too: "Save" may be the end of "Don't Save".
    @Test func aPartOfATextIsJudgedByTheWholeText() {
        #expect(Risk.reason(word("Save", whole: "Delete and Save"), request: "press Save") != nil)
        #expect(Policy.forbidden(word("Quit", whole: "Force Quit")) != nil)
        #expect(Sight.detail(word("Save", whole: "Don't Save"))?.english.contains("Don't Save") == true)
        #expect(Sight.detail(Control(role: "Button", label: "Save")) == nil)
    }

    /// The same word twice: LordMouse never picks one.
    @Test func twoEqualWordsAreNumbered() async {
        let n = Notes(), d = drawn(["Open", "Map", "Settings", "Open"]), e = engine(n)
        await showing(d, n) {
            let first = await e.perform("press Open", pid: -1, controls: []).0
            #expect(!first.ok && first.english.contains("2") && n.asked.isEmpty && n.pressed.isEmpty && n.numbers.count == 2)
            let second = await e.perform("number 2", pid: -1, controls: []).0
            #expect(second.ok && n.asked.count == 1 && n.pressed.count == 1 && n.pressed[0].frame.intersects(d.places[3]))
        }
    }

    /// Apple Intelligence picks among the words, after what the app itself names. It may be wrong, so that asks too.
    @Test func theOnDeviceModelPicksAmongTheWords() async {
        let n = Notes(), d = drawn(menus[0].words), e = engine(n, ai: true)
        e.choose = { _, from, _ in n.offered.append(from.map(\.label)); return from.first { $0.label == "Load Game" } }
        let o = await showing(d, n) { await e.perform("carry on where I left off", pid: -1, controls: []).0 }
        #expect(o.ok && n.pictures == 1 && n.offered.last.map(Set.init) == Set(menus[0].words) && n.asked.count == 1 && n.pressed.map(\.label) == ["Load Game"])
    }

    @Test func withACloudAITheEngineTakesNoPicture() async {
        let n = Notes(), d = drawn(menus[0].words), e = engine(n)
        e.canHandOver = true
        _ = await showing(d, n) { await e.perform("press Load Game", pid: -1, controls: []) }
        #expect(e.stuck && n.pictures == 0 && n.pressed.isEmpty)
    }

    /// The chosen cloud AI gets the words only with the setting on, and other AI agents never get them.
    @Test func wordsGoToACloudAIOnlyWithTheSettingOn() async {
        let d = drawn(menus[0].words), cloud = Cloud(.init(provider: .claude, model: "claude-opus-5-6", key: "k"))
        for on in [true, false] {
            let a = Agent(cloud), n = Notes()
            a.reads = on; a.read = { _ in .init() }
            let (text, pictures) = await showing(d, n) { await a.look(-1) }
            #expect(text.contains("Word \"Load Game\"") == on && (n.pictures > 0) == on, "\(text)")
            #expect(pictures.isEmpty && !text.contains("creenshot"), "the words go to it, and no picture")
        }
        // An app that names its things: the picture goes along as before, without a second list.
        let a = Agent(cloud), n = Notes()
        a.sees = true; a.reads = true; a.read = { _ in var v = Screen.View(); v.controls = [Control(role: "Button", label: "Play", frame: CGRect(x: 200, y: 200, width: 60, height: 20))]; return v }
        #expect(await showing(d, n) { await a.look(-1).0 }.contains("Word \"") == false)
        let other = Notes()
        #expect(await showing(d, other) { await Agent.describe(-1) }.contains("Load Game") == false && other.pictures == 0)
    }

    @Test func theCloudAIsClickOnAWordAsksFirst() async {
        let cloud = Cloud(.init(provider: .claude, model: "claude-opus-5-6", key: "k"))
        for how in ["press", "double", "right"] {
            let a = Agent(cloud), n = Notes()
            a.confirm = { q in n.asked.append(q); return false }
            a.hands = { c, _, _ in n.pressed.append(c); return .worked("Clicked") }
            let r = await a.press(word("Load Game"), pid: -1, how: how)
            #expect(n.asked.count == 1 && n.asked[0].detail == Sight.detail(word("Load Game"))?.text && r.stop && n.pressed.isEmpty, "\(how)")
        }
        // A drag from or to a word is one between two spots, and each word is checked.
        let a = Agent(cloud), n = Notes()
        a.confirm = { q in n.asked.append(q); return false }
        let named = Control(role: "Button", label: "Photo", frame: CGRect(x: 1, y: 1, width: 20, height: 20)), d = CGPoint(x: 230, y: 208)
        #expect(await a.atPoint(.zero, drag: d, from: named, said: "Photo", right: false, count: 1, pid: -1, read: [named, word("Delete")]).stop && n.asked.count == 1 && n.asked[0].risky)
        #expect(await a.atPoint(.zero, drag: d, from: named, said: "Photo", right: false, count: 1, pid: -1, read: [named, word("Force Quit")]).stop && n.asked.count == 1)
        // On a page that is one big canvas, the page's title says nothing about the spot, and a harmless word asks too.
        a.under = { _, _ in Control(role: "WebArea", label: "My game", frame: window) }
        #expect(await a.atPoint(.zero, drag: d, from: named, said: "Photo", right: false, count: 1, pid: -1, read: [named, word("Slot 2")]).stop && n.asked.count == 2)
    }

    // MARK: the click itself, with a stand-in for the mouse

    /// `looks`: the pictures one after another; the last one stays.
    private func click(_ c: Control, _ looks: [Eyes.Look], there: Control? = nil, how: String = "press") async throws -> (Outcome, [CGPoint]) {
        final class Taps: @unchecked Sendable { var at: [CGPoint] = [], left: [Eyes.Look] = [] }
        let t = Taps(); t.left = looks
        let o = try await Eyes.$pretend.withValue(.init(app: nil, picture: { t.left.count > 1 ? t.left.removeFirst() : t.left.first })) {
            try await Sight.click(c, how: how, pid: -1, there: { _, _ in (nil, there) }, tap: { p, _, _ in t.at.append(p) })
        }
        return (o, t.at)
    }
    private func found(_ name: String, _ d: Drawn) async throws -> Control {
        let hits = Sight.find(name, in: try await Sight.read(d.look, .latin))
        return Sight.control(try #require(hits.first), window: d.look.frame)
    }

    @Test func theClickLandsOnTheWordAndSeesWhatChanged() async throws {
        let before = drawn(["New Game", "Load Game", "Quit"]), after = drawn(["Slot 1", "Slot 2", "Back"]), c = try await found("Load Game", before)
        let (done, at) = try await click(c, [before.look, before.look, after.look])
        #expect(done.english == "Clicked Load Game" && at.count == 1 && before.places[1].contains(at[0]))
        let (same, _) = try await click(c, [before.look])
        #expect(!same.english.contains("Clicked Load Game") && same.english.contains("didn't see anything change"))
        let (moving, _) = try await click(c, [before.look, drawn(["New Game", "Load Game", "Quit", "Score 12"]).look])
        #expect(moving.english.contains("moves by itself"))
        #expect(try await click(c, [before.look, before.look, after.look], how: "double").0.english == "Double-clicked Load Game")
    }

    /// The window may be moved while the question waits.
    @Test func theClickFollowsTheWindow() async throws {
        let c = try await found("Load Game", drawn(["New Game", "Load Game", "Quit"]))
        let moved = drawn(["New Game", "Load Game", "Quit"], in: window.offsetBy(dx: 220, dy: -60))
        let (_, at) = try await click(c, [moved.look, moved.look, drawn(["Slot 1"], in: moved.look.frame).look])
        #expect(at.count == 1 && moved.places[1].contains(at[0]))
    }

    /// The yes was for "Load Game". It doesn't count for what stands there now.
    @Test func aWordThatChangedOrWentIsNotClicked() async throws {
        let c = try await found("Load Game", drawn(["New Game", "Load Game", "Quit"]))
        for now in ["Delete Game", "Pay now"] {
            do { _ = try await click(c, [drawn(["New Game", now, "Quit"]).look]); Issue.record("clicked \(now)") }
            catch let r as Hands.Renamed { #expect(r.now.label == now && r.now.seen != nil) }
        }
        let (gone, at) = try await click(c, [drawn(["New Game"]).look])
        #expect(!gone.ok && gone.english.contains("isn't on screen any more") && at.isEmpty)
        // Another size: a different window, or all of it laid out anew.
        #expect(try await click(c, [drawn(["New Game", "Load Game", "Quit"], in: CGRect(x: 140, y: 90, width: 1000, height: 700)).look]).1.isEmpty)
    }

    @Test func whatTheAppNamesAtThatSpotCountsMore() async throws {
        let d = drawn(["New Game", "Load Game", "Quit"]), c = try await found("Load Game", d), spot = d.places[1].insetBy(dx: -10, dy: -8)
        do { _ = try await click(c, [d.look], there: Control(role: "Button", label: "Delete everything", frame: spot)); Issue.record("clicked") }
        catch let r as Hands.Renamed { #expect(r.now.label == "Delete everything" && r.now.seen == nil) }
        // The same name, or one for the whole page, changes nothing.
        for there in [Control(role: "Button", label: "Load Game", frame: spot), Control(role: "WebArea", label: "My game", frame: window), Control(role: "Group", label: "Canvas", frame: window)] {
            #expect(try await click(c, [d.look, d.look, drawn(["Slot 1"]).look], there: there).1.count == 1, "\(there.role)")
        }
        let (secret, at) = try await click(c, [d.look], there: Control(role: "TextField", label: "Password", frame: spot, secure: true))
        #expect(!secret.ok && at.isEmpty)
    }

    /// The whole way: the word turns into "Pay now" while the question waits, so there is a second question.
    @Test func aNewWordAtThatSpotAsksAgain() async {
        let n = Notes(), before = drawn(["New Game", "Load Game", "Quit"]), e = engine(n), e2 = drawn(["New Game", "Pay now", "Quit"])
        e.confirm = { q in n.asked.append(q); return n.asked.count == 1 }
        e.hands = { c, how, pid in
            try await Eyes.$pretend.withValue(.init(app: nil, picture: { e2.look })) { try await Sight.click(c, how: how, pid: pid, there: { _, _ in (nil, nil) }, tap: { _, _, _ in n.pressed.append(c) }) }
        }
        let o = await showing(before, n) { await e.perform("press Load Game", pid: -1, controls: []).0 }
        #expect(!o.ok && n.asked.map(\.said.english) == ["Click Load Game", "Click Pay now"] && n.asked.last?.detail?.contains("Load Game") == true && n.pressed.isEmpty)
    }

    // MARK: a click by position, with a stand-in for the mouse

    /// The AI clicks or drags in a window: `shows` is what it looks like, by how often the mouse did something and how often it was looked at.
    private func byPosition(_ input: [String: Any], controls: [Control] = [], sees: Bool = true, typing: Bool = false, shows: @escaping @Sendable (_ clicks: Int, _ looks: Int) -> Eyes.Look) async -> (Outcome?, Clicks, looks: Int) {
        let a = Agent(Cloud(.init(provider: .onDevice, model: ""))), clicks = Clicks(), n = Notes()
        a.sees = true; a.confirm = { _ in true }; a.read = { _ in .init(controls: controls) }; a.under = { _, _ in nil }
        a.offLimits = { _ in nil }
        return await Eyes.$pretend.withValue(.init(app: nil, picture: { n.picture { shows(0, 0) } })) {
            _ = await a.look(-1)
            a.sees = sees
            let before = n.pictures
            let o = await Eyes.$pretend.withValue(.init(app: nil, typing: typing, picture: { n.picture { shows(clicks.all.count, n.pictures) } })) {
                await Hands.$pretendMouse.withValue({ clicks.add($0, $1) }) {
                    // The picture is there already, as after a look: with pictures off, or none allowed, the click itself is what is tried.
                    await a.atPoint(CGPoint(x: 300, y: 300), drag: (input["to"] as? CGPoint), from: nil, said: "the blue ship", right: false, count: 1, pid: -1).outcome
                }
            }
            return (o, clicks, n.pictures - before)
        }
    }

    @Test func aClickThatOnlyShowsInThePictureCounts() async {
        let before = drawn(["New Game", "Load Game"]).look, after = drawn(["Slot 1", "Slot 2"]).look
        for to in [nil, CGPoint(x: 500, y: 400)] {
            let input = to.map { ["to": $0] } ?? [:], did = to == nil ? "Clicked the blue ship" : "Dragged the blue ship"
            let (done, at, _) = await byPosition(input) { c, _ in c == 0 ? before : after }
            #expect(done == .worked(Said(verbatim: did)) && at.all.count == 1 && at.all.first?.1 == to, "\(String(describing: done))")
            let (same, _, _) = await byPosition(input) { _, _ in before }
            #expect(same?.ok == false && same?.english.contains("didn't see anything change") == true)
        }
    }

    /// A clock, or a game that goes on: it would have changed anyway.
    @Test func aWindowThatMovesByItselfProvesNothing() async {
        let ticks = (0..<6).map { drawn(["New Game", "Time \($0 * 7)"]).look }
        let start = Date()
        let clock: @Sendable (Int, Int) -> Eyes.Look = { _, _ in ticks[min(5, Int(Date().timeIntervalSince(start)))] }
        for to in [nil, CGPoint(x: 500, y: 400)] {
            let (o, at, _) = await byPosition(to.map { ["to": $0] } ?? [:], shows: clock)
            #expect(o?.ok == false && o?.english.contains("moves by itself") == true && at.all.count == 1, "\(String(describing: o))")
        }
    }

    /// Where the app names its things it says itself what changed, and with pictures off none is taken.
    @Test func noPictureIsTakenWhereItIsNotNeededOrAllowed() async {
        let before = drawn(["New Game", "Load Game"]).look, after = drawn(["Slot 1", "Slot 2"]).look
        let named = (0..<12).map { Control(role: "Row", label: "Row \($0)", frame: CGRect(x: 0, y: CGFloat($0) * 66, width: 1200, height: 60)) }
        for (controls, sees, typing) in [(named, true, false), ([], false, false), ([], true, true)] {
            let (o, at, looks) = await byPosition([:], controls: controls, sees: sees, typing: typing) { c, _ in c == 0 ? before : after }
            #expect(o?.ok == false && o?.english.contains("didn't see anything change") == true && at.all.count == 1 && looks == 0)
        }
    }
}
