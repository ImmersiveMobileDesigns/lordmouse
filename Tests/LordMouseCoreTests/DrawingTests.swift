import CoreGraphics
import Foundation
import Testing
@testable import LordMouseCore

private let room = CGRect(x: 0, y: 0, width: 1440, height: 900)
private func button(_ label: String, _ x: Double, _ y: Double, _ w: Double = 80, _ h: Double = 24) -> Control { Control(role: "Button", label: label, frame: CGRect(x: x, y: y, width: w, height: h)) }
private func size(_ s: String) -> CGSize { CGSize(width: Double(s.count) * 8 + 20, height: 26) }
private func laid(_ d: [Drawing], avoid: [CGRect] = []) -> Drawing.Layout { Drawing.layout(d, screens: [room], avoid: avoid, size: size) }
private func around(_ lines: [[CGPoint]]) -> CGRect { Drawing.around(lines.flatMap { $0 }) }

@Test func aCircleGoesRoundTheWholeThing() {
    for r in [CGRect(x: 200, y: 200, width: 80, height: 24), CGRect(x: 200, y: 200, width: 700, height: 20), CGRect(x: 300, y: 100, width: 18, height: 500), CGRect(x: 400, y: 300, width: 16, height: 16)] {
        let line = Drawing(.circle, on: r).lines(in: room)[0], o = around([line])
        for p in [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY)] {
            let x = (p.x - o.midX) / (o.width / 2), y = (p.y - o.midY) / (o.height / 2)
            #expect(x * x + y * y <= 1.02, "\(r)")
        }
        #expect(o.width - r.width <= max(r.width, 70) && o.height - r.height <= max(r.height * 0.6, 40), "\(r) \(o)")
        #expect(hypot(line[0].x - line.last!.x, line[0].y - line.last!.y) < 1)      // it closes
    }
}

@Test func everyShapeStaysOnTheScreen() {
    let inner = room.insetBy(dx: 8, dy: 8).insetBy(dx: -1.1, dy: -1.1)      // a straight line counts as 1 point thick
    for shape in Drawing.Shape.allCases {
        for corner in [CGRect(x: 0, y: 0, width: 60, height: 20), CGRect(x: 1400, y: 880, width: 40, height: 20), CGRect(x: 0, y: 870, width: 1440, height: 30)] {
            let line = shape == .ink ? [CGPoint(x: corner.minX - 30, y: corner.minY), CGPoint(x: corner.midX, y: corner.maxY + 40), CGPoint(x: corner.maxX, y: corner.midY)] : []
            let l = laid([Drawing(shape, on: corner, points: line, words: "Over here")])
            #expect(l.marks.count == 1)
            for m in l.marks {
                #expect(m.lines.allSatisfy { inner.contains(around([$0])) } || shape == .arrow, "\(shape)")
                #expect(m.label.map(inner.contains) == true, "\(shape) \(corner) \(m.label!)")
            }
            #expect(l.clear.map(room.contains) == true)
        }
    }
}

@Test func wordsKeepClearOfWhatIsAroundThem() {
    let save = button("Save", 600, 400), others = [button("Cancel", 690, 400), button("Name", 560, 430, 200), button("Title", 560, 360, 200, 30)]
    let bar = CGRect(x: 400, y: 440, width: 440, height: 120)
    for shape in [Drawing.Shape.circle, .box, .underline, .arrow, .text] {
        let l = laid([Drawing(shape, on: save.frame, words: "This one", by: save, isOn: true, among: others)], avoid: [bar]), label = l.marks[0].label!
        #expect(!label.intersects(save.frame) && !label.intersects(bar), "\(shape) \(label)")
        #expect(others.allSatisfy { !$0.frame.intersects(label) }, "\(shape) \(label)")
        #expect(l.clear.map { c in !c.intersects(label) && !c.intersects(save.frame) && !c.intersects(bar) } == true, "\(shape)")
    }
    // Two of them side by side don't write over each other.
    let two = laid([Drawing(.circle, on: save.frame, words: "First"), Drawing(.circle, on: others[0].frame, words: "Second")])
    #expect(!two.marks[0].label!.intersects(two.marks[1].label!) && !two.marks[0].label!.intersects(others[0].frame) && !two.marks[1].label!.intersects(save.frame))
}

@Test func anArrowEndsAtTheThing() {
    let r = CGRect(x: 600, y: 400, width: 80, height: 24), l = laid([Drawing(.arrow, on: r)]).marks[0]
    let tip = l.lines[0].last!
    #expect(!r.contains(tip) && r.insetBy(dx: -14, dy: -14).contains(tip))
    #expect(l.lines.count == 2 && l.lines[1][1] == tip)
    // In a corner of the screen it comes from where there is room.
    let corner = laid([Drawing(.arrow, on: CGRect(x: 1380, y: 860, width: 50, height: 30))]).marks[0]
    #expect(corner.lines.allSatisfy { room.contains(around([$0])) })
    // From one thing to another it touches neither.
    let a = CGRect(x: 100, y: 100, width: 100, height: 30), b = CGRect(x: 500, y: 300, width: 100, height: 30), way = Drawing.between(a, b)
    #expect(way.count == 2 && !a.contains(way[0]) && a.insetBy(dx: -12, dy: -12).contains(way[0]) && !b.contains(way[1]) && b.insetBy(dx: -12, dy: -12).contains(way[1]))
    #expect(Drawing.arrow([CGPoint(x: 5, y: 5), CGPoint(x: 6, y: 5)]).isEmpty)
}

@Test func aLineOfItsOwnGoesThroughItsPoints() {
    let p = [CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 50), CGPoint(x: 210, y: 300), CGPoint(x: 600, y: 310)], line = Drawing.smooth(p)
    for q in p { #expect(line.contains { hypot($0.x - q.x, $0.y - q.y) < 0.01 }) }
    #expect(Drawing.around(p).insetBy(dx: -40, dy: -40).contains(Drawing.around(line)))
    #expect(Drawing.smooth([p[0], p[0]]).isEmpty)
    #expect(Agent.points([1, 2, 3, 4]) == [CGPoint(x: 1, y: 2), CGPoint(x: 3, y: 4)] && Agent.points([[1, 2], [3, 4]]) == Agent.points([1, 2, 3, 4]))
    #expect(Agent.points([["x": 1, "y": 2]]) == [CGPoint(x: 1, y: 2)] && Agent.points([1]).isEmpty && Agent.points(nil).isEmpty && Agent.points("1, 2").isEmpty)
}

@Test func whatIsWrittenIsOneShortLine() {
    #expect(Drawing.clean("  Press\nthis \u{202E}one\u{0007}  ") == "Press this one")
    #expect(Drawing.clean(String(repeating: "a", count: 200)).count == Drawing.mostWords)
    #expect(Drawing.clean("👨‍👩‍👧 family") == "👨‍👩‍👧 family")
    #expect(Drawing.Shape.named("Oval") == .circle && Drawing.Shape.named("rectangle") == .box && Drawing.Shape.named("banana") == nil)
    #expect(Drawing.Color.named("Orange") == .amber && Drawing.Color.named("RED") == .red && Drawing.Color.named("teal") == nil)
}

@Test func aDrawingGoesWhereItsThingGoes() {
    let save = button("Save", 100, 100), d = Drawing(.circle, on: save.frame, by: save, isOn: true), to = CGRect(x: 150, y: 60, width: 90, height: 24)
    #expect(d.moved(to: to).thing == to)
    let beside = Drawing(.text, on: CGRect(x: 200, y: 200, width: 24, height: 24), words: "Here", by: save), ink = Drawing(.ink, points: [CGPoint(x: 10, y: 10), CGPoint(x: 50, y: 60)], by: save)
    #expect(beside.moved(to: to).thing == CGRect(x: 250, y: 160, width: 24, height: 24))
    #expect(ink.moved(to: to).points == [CGPoint(x: 60, y: -30), CGPoint(x: 100, y: 20)])
}

/// These put their own windows on the screen, one after another.
@Suite(.serialized) struct WhereDrawingsShow {
    typealias W = Drawing.Window
    private func with<T>(_ w: [W], _ f: () async -> T) async -> T { let was = Drawing.windows; Drawing.windows = { w }; defer { Drawing.windows = was }; return await f() }
    private let app = W(pid: -1, frame: CGRect(x: 0, y: 0, width: 800, height: 600))

    @Test func notOverAnotherWindow() async {
        let r = CGRect(x: 100, y: 100, width: 80, height: 24), over = CGRect(x: 50, y: 50, width: 300, height: 300)
        func now(_ w: [W]) async -> Drawing.Now? { await with(w) { Drawing.hides(r, -1) } }
        #expect(await now([app]) == nil)
        #expect(await now([W(pid: 7, frame: over), app]) == .behind)
        #expect(await now([app, W(pid: 7, frame: over)]) == nil)                         // that one is behind the app
        #expect(await now([W(pid: 7, frame: over, layer: 25), app]) == nil)              // a menu bar item's own layer
        #expect(await now([W(pid: 7, frame: over, alpha: 0), app]) == nil)               // there, but not to be seen
        #expect(await now([W(pid: -1, frame: over), app]) == nil)                        // the app's own dialog, with the thing in it
        #expect(await now([W(pid: -1, frame: CGRect(x: 400, y: 400, width: 100, height: 100))]) == .scrolled)
        #expect(await now([W(pid: 7, frame: over)]) == .behind)                          // on another desktop, or in the Dock
    }

    private func agent() -> (Agent, Drew) {
        let a = Agent(Cloud(.init(provider: .onDevice, model: ""))), drew = Drew()
        a.offLimits = { _ in nil }; a.read = { _ in .init(controls: [button("Save", 100, 100), button("Send", 300, 100)]) }
        a.hands = { c, _, _ in await drew.add("press \(c.label)"); return .worked("Pressed \(c.label)") }
        a.onDraw = { d in await drew.add(d.map { "\($0.shape) \($0.words)".trimmingCharacters(in: .whitespaces) } ?? "clear"); if let d { await drew.keep(d) } }
        a.controls = [1: button("Save", 100, 100), 2: button("Send", 300, 100)]
        a.sees = true; a.shot = .init(jpeg: Data(), pixels: CGSize(width: 400, height: 300), frame: app.frame)      // half as big as the window
        return (a, drew)
    }
    actor Drew { var all: [String] = [], drawings: [Drawing] = []; func add(_ s: String) { all.append(s) }; func keep(_ d: Drawing) { drawings.append(d) } }
    private func call(_ name: String, _ input: [String: Any]) -> Cloud.Call { .init(id: UUID().uuidString, name: name, input: input) }

    @Test func theAIDrawsWhatItNames() async {
        await with([app]) {
            let (a, drew) = agent()
            let r = await a.perform(call("draw", ["shape": "circle", "id": 1, "text": "Saves\nit", "color": "red"]), pid: -1)
            #expect(!r.error && r.text.hasPrefix("Drawn") && r.outcome == nil)
            _ = await a.perform(call("draw", ["shape": "arrow", "id": 1, "to": 2]), pid: -1)
            _ = await a.perform(call("draw", ["shape": "ink", "points": [5, 5, 20, 20, 45, 10]]), pid: -1)
            _ = await a.perform(call("draw", ["shape": "text", "x": 150, "y": 150, "text": "Nothing here yet"]), pid: -1)
            let d = await drew.drawings
            #expect(await drew.all == ["circle Saves it", "arrow", "ink", "text Nothing here yet"])
            #expect(d[0].color == .red && d[0].thing == CGRect(x: 100, y: 100, width: 80, height: 24) && d[1].points.count == 2 && d[2].points == [CGPoint(x: 10, y: 10), CGPoint(x: 40, y: 40), CGPoint(x: 90, y: 20)])
            #expect(d[3].thing == CGRect(x: 288, y: 288, width: 24, height: 24))
        }
    }

    @Test func itSaysWhyItCantDraw() async {
        func why(_ input: [String: Any], _ w: [W], away: Bool = false, mine: Bool = false) async -> String {
            await with(w) { let (a, drew) = agent(); a.away = away; a.fromPerson = mine; let r = await a.perform(call("draw", input), pid: -1); #expect(r.error); #expect(await drew.all.isEmpty); return r.text }
        }
        #expect(await why([:], [app]).hasPrefix("Draw what?"))
        #expect(await why(["shape": "circle"], [app]).hasPrefix("Draw on what?"))
        #expect(await why(["shape": "circle", "id": 9], [app]).contains("nothing with that number"))
        #expect(await why(["shape": "ink", "points": [1, 2]], [app]).hasPrefix("ink needs points"))
        #expect(await why(["shape": "text", "id": 1], [app]).hasPrefix("Which words?"))
        #expect(await why(["shape": "circle", "id": 1], [W(pid: 7, frame: app.frame), app]).contains("behind"))
        #expect(await why(["shape": "circle", "x": 900, "y": 100], [app]).contains("outside the window"))
        #expect(await why(["shape": "ink", "points": [10, 10, 40, 900]], [app]).contains("outside the window"))
        // Numbers that no whole number can hold.
        #expect(await why(["shape": "ink", "points": [10, 10, 1e300, -1e300]], [app]).contains("outside the window"))
        #expect(await why(["shape": "circle", "x": Int.max, "y": Int.min], [app]).contains("outside the window"))
        #expect(await why(["shape": "box", "x": 10, "y": 10, "width": Int.max, "height": Int.max], [W(pid: 7, frame: app.frame), app]).contains("behind"))
        #expect(await why(["shape": "circle", "id": 2], [W(pid: -1, frame: CGRect(x: 0, y: 0, width: 200, height: 600))]).contains("out of view"))
        #expect(await why(["shape": "circle", "id": 1], [app], away: true).contains("phone"))
    }

    /// In one reply: what is drawn goes before the next press, a drawing that didn't work holds the answer back, and there's an end to it.
    @Test func aDrawingGoesWithTheNextAction() async {
        func run(_ replies: [[Cloud.Call]]) async -> ([String], [String]) {
            await with([app]) {
                let (a, drew) = agent()
                nonisolated(unsafe) var left = replies, told: [String] = []
                a.think = { _, c in
                    told.append(c.messages.map { "\($0["content"] ?? "")" }.joined(separator: "\n"))
                    return .init(calls: left.isEmpty ? [call("finish", ["message": "End.", "success": true])] : left.removeFirst())
                }
                _ = await a.run("show me how saving works", pid: -1)
                return (await drew.all, told)
            }
        }
        let done = call("finish", ["message": "It saves.", "success": true])
        let (first, _) = await run([[call("draw", ["shape": "circle", "id": 1]), call("draw", ["shape": "box", "id": 2])], [call("press", ["id": 1])], [done]])
        #expect(first == ["circle", "box", "clear", "press Save"])
        // It stays under the answer.
        let (last, _) = await run([[call("draw", ["shape": "circle", "id": 1]), done]])
        #expect(last == ["circle"])
        let (held, told) = await run([[call("draw", ["shape": "circle", "id": 77]), done], [done]])
        #expect(held.isEmpty && told.count == 2 && told[1].contains("nothing with that number"))
        let (many, _) = await run([(0..<20).map { _ in call("draw", ["shape": "circle", "id": 1]) }, [done]])
        #expect(many.count == Drawing.most)
    }

    @Test func withoutAnAI() async {
        await with([app]) {
            let e = Engine(), drew = Drew(), all = [button("Save", 100, 100), button("Send", 300, 100), button("Circle tool", 500, 100)]
            e.problem = { Said("No AI.") }
            e.hands = { c, _, _ in await drew.add("press \(c.label)"); return .worked("Pressed \(c.label)") }
            e.onDraw = { d in await drew.add(d.map { "\($0.shape) \($0.color) \($0.words)".trimmingCharacters(in: .whitespaces) } ?? "clear") }
            func ask(_ s: String) async -> String { let (o, _, _) = await e.perform(s, pid: -1, controls: all); if case .worked(let t) = o { return t.english }; return "no" }
            #expect(await ask("circle the Save button") == "Marked Save on the screen.")
            #expect(await ask("draw a red arrow to Send saying “this one”") == "Marked Send on the screen.")
            #expect(await ask("circle Banana") == "no")
            #expect(await ask("Circle tool") == "Pressed Circle tool")
            #expect(await drew.all == ["circle amber", "arrow red this one", "press Circle tool"])
            e.hadDrawing = true; #expect(await ask("clear the drawing") == "The drawing is gone.")
            e.drewLast = true; #expect(await ask("undo that") == "The drawing is gone.")
            e.hadDrawing = false; e.drewLast = false; #expect(await ask("delete the drawing") == "no")      // the app's own, for the AI
        }
    }
}

@Test func whatDrawsAndWhatDoesNot() {
    let draws: [String: Language.Instant] = [
        "Circle the Save button.": .draw(.circle, on: "Save button", words: "", color: .amber),
        "please circle Save in red": .draw(.circle, on: "Save", words: "", color: .red),
        "draw a box around the total in blue saying “your price”": .draw(.box, on: "total", words: "your price", color: .blue),
        "draw an orange arrow pointing to Send": .draw(.arrow, on: "Send", words: "", color: .amber),
        "put a line under Subject": .draw(.underline, on: "Subject", words: "", color: .amber),
        "point at the search field": .draw(.arrow, on: "search field", words: "", color: .amber),
        "circle “Log in”": .draw(.circle, on: "Log in", words: "", color: .amber),
        "clear the drawings": .clearDrawing, "remove the circle": .clearDrawing, "Erase all the arrows from the screen": .clearDrawing, "clear what you drew": .clearDrawing]
    for (s, i) in draws { #expect(Language.instant(s) == i, "\(s): \(String(describing: Language.instant(s)))") }
    for s in ["highlight the title", "underline this word", "draw a cat", "draw a circle", "circle", "make a box", "mark as read", "remove the box office tab", "add a line to the table", "put a line to the left", "draw a line to Bob", "what is circled?", "point", "delete the message"] {
        let i = Language.instant(s)
        if case .draw? = i { Issue.record("\(s) draws") }; if case .clearDrawing? = i { Issue.record("\(s) clears") }
    }
    #expect(Language.steps("circle Save, then circle Send") == ["circle Save", "circle Send"])
}

@Test(arguments: [
    ("de", ["Kreise Sichern ein", "Zeichne einen Kreis um Sichern", "bitte Sichern einkreisen"], ["Zeig auf Sichern", "Zeichne einen Pfeil auf Sichern"], ["Lösch die Zeichnung", "Zeichnungen entfernen", "mach die Kreise weg"], "Sichern"),
    ("es", ["Rodea Guardar con un círculo", "dibuja un círculo alrededor de Guardar"], ["Señala Guardar", "dibuja una flecha hacia Guardar"], ["Borra el dibujo", "quita las flechas"], "Guardar"),
    ("fr", ["Entoure Enregistrer", "dessine un cercle autour de Enregistrer"], ["Pointe vers Enregistrer", "dessine une flèche vers Enregistrer"], ["Efface le dessin", "enlève les flèches"], "Enregistrer"),
    ("it", ["Cerchia Salva", "disegna un cerchio intorno a Salva"], ["Indica Salva", "disegna una freccia verso Salva"], ["Cancella il disegno", "togli le frecce"], "Salva"),
    ("nl", ["Omcirkel Bewaar", "teken een cirkel om Bewaar"], ["Wijs Bewaar aan", "teken een pijl naar Bewaar"], ["Wis de tekening", "haal de pijlen weg"], "Bewaar"),
    ("pt", ["Circule Salvar", "desenhe um círculo em volta de Salvar"], ["Aponte para Salvar", "desenhe uma seta para Salvar"], ["Apague o desenho", "remova as setas"], "Salvar"),
    ("hi", ["सहेजें पर गोला बनाओ", "सहेजें के चारों ओर गोला बनाओ"], ["सहेजें पर तीर बनाओ", "सहेजें की ओर तीर दिखाओ"], ["ड्रॉइंग हटाओ", "तीर मिटाओ"], "सहेजें"),
    ("ja", ["保存を丸で囲んで", "保存に丸をつけてください"], ["保存に矢印をつけて", "保存を指して"], ["描いたものを消して", "矢印を消してください"], "保存"),
    ("ko", ["저장에 동그라미 쳐 줘", "저장을 동그라미로 표시해 줘"], ["저장에 화살표 그려 줘", "저장을 가리켜 줘"], ["그림 지워 줘", "화살표를 지워 줘"], "저장"),
    ("zh", ["圈出保存", "把保存圈起来", "在保存上画个圈"], ["用箭头指出保存", "给保存加个箭头"], ["清除画的东西", "把箭头去掉"], "保存"),
])
func drawingInEveryLanguage(_ code: String, _ circles: [String], _ arrows: [String], _ clears: [String], _ name: String) {
    Words.$ownCodes.withValue([code]) {
        for s in circles { #expect(Language.instant(s) == .draw(.circle, on: name, words: "", color: .amber), "\(s): \(String(describing: Language.instant(s)))") }
        for s in arrows { #expect(Language.instant(s) == .draw(.arrow, on: name, words: "", color: .amber), "\(s): \(String(describing: Language.instant(s)))") }
        for s in clears { #expect(Language.instant(s) == .clearDrawing, "\(s): \(String(describing: Language.instant(s)))") }
    }
}
