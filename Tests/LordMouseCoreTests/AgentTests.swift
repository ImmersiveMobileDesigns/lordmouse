import CoreGraphics
import Testing
@testable import LordMouseCore

private func at(_ role: String, _ label: String, _ x: Double, _ y: Double, _ w: Double = 80) -> Control { Control(role: role, label: label, frame: CGRect(x: x, y: y, width: w, height: 30)) }

@Test func aReadoutThatChangesDoesNotEndARunOfActions() {
    let before = [at("Custom", "Display is 0", 20, 40), at("Button", "One", 20, 200), at("Button", "Two", 110, 200), at("Button", "Equals", 200, 300)]
    let things = Set(before.map(Agent.kind)), places = Set(before.map(Agent.place))
    let key = [at("Custom", "Display is 1", 20, 40)] + before[1...]
    #expect(!Agent.offersNew(things, places, key, strict: false) && Agent.offersNew(things, places, key, strict: true))
    #expect(Agent.stillListed([before[2], before[3]], key))
    #expect(Agent.offersNew(things, places, before + [at("Button", "Delete", 400, 400), at("Button", "Cancel", 500, 400)], strict: false))
    let renamed = Array(before[0...2]) + [at("Button", "Really delete?", 200, 300)]
    #expect(!Agent.offersNew(things, places, renamed, strict: false) && !Agent.stillListed([before[3]], renamed))
}
@Test func aWaitEndsWhenThereIsSomethingNewToPress() {
    let before: Set<String> = [Agent.noDigits("Button|Pause"), Agent.noDigits("Button|Resend in 30")]
    #expect(Agent.cameUp([at("Button", "Pause", 0, 0), at("Button", "Skip", 0, 50)], before: before)?.label == "Skip")
    #expect(Agent.cameUp([at("Text", "Ad ends in 5", 0, 0)], before: before) == nil)
    #expect(Agent.cameUp([at("Button", "Resend in 29", 0, 0)], before: before) == nil, "a countdown is nothing new")
}
@Test func aListWithMoreToLoadIsNotTheEndOfTheSearch() {
    for y in ["Show more maps", "Load more", "Next page", "See all"] { #expect(Agent.leadsOn(y)) }
    for n in ["More actions", "Next", "Show moreover", "Save"] { #expect(!Agent.leadsOn(n)) }
    #expect(Agent.notFound("None of the maps has that name.") && Agent.notFound("I couldn’t find it.") && !Agent.notFound("Which note do you mean?"))
}
@Test func aGuideNoteHasTheStepAndAShortWhy() {
    #expect(Agent.noteText(1, "Press Save", "") == "1. Press Save")
    #expect(Agent.noteText(2, "Press Share", "  It opens\n the sharing   menu. ") == "2. Press Share\nIt opens the sharing menu.")
    let long = Agent.noteText(3, "Press Go", String(repeating: "word ", count: 80))
    #expect(long.count < 170 && long.hasSuffix("…"))
}
@Test func somethingWithNoNameIsAskedAboutInPlainWords() {
    func words(_ role: String) -> String { Control(role: role, label: Screen.noName).kindInWords }
    #expect(words("Button") == "a button" && words("CheckBox") == "a checkbox" && words("PopUpButton") == "a menu" && words("RadioButton") == "an option")
    #expect(words("Image") == "something")
    // Everything that can be pressed without a name has a word of its own. Boxes to type in, rows and cells never go without one.
    let named = Control.fieldRoles.union(["Row", "Cell"])
    for r in Screen.pressable.map({ String($0.dropFirst(2)) }) where !named.contains(r) { #expect(words(r) != "something", "\(r)") }
}
@Test func sayingNoToAConsentBoxNeedsNoQuestion() {
    #expect(Policy.declinesConsent("Reject all", choices: ["Accept all", "Reject all"], words: "Your privacy We use cookies to remember your mixes"))
    #expect(Policy.declinesConsent("Not now", choices: ["Allow", "Not now"], words: "Turn on notifications? We'll tell you."))
    #expect(!Policy.declinesConsent("Decline", choices: ["Accept", "Decline"], words: "Planning workshop, Friday 1 PM"))
    #expect(!Policy.declinesConsent("Accept all", choices: ["Reject all"], words: "We use cookies"))
}
@Test func whetherRequestsStayHereGoesByTheRealAddress() {
    for a in ["http://127.0.0.1:11434/v1", "http://localhost:3000/api", "http://[::1]:8080/v1", "http://my.localhost/v1"] { #expect(Cloud.isLocal(a)) }
    for a in ["http://192.168.1.20:11434/v1", "https://127.0.0.1.example.com/v1", "https://localhost.example.com", "http://user@example.com/v1", ""] { #expect(!Cloud.isLocal(a)) }
    #expect(!Cloud.isRemote(.ollama, address: "http://127.0.0.1:11434/v1") && Cloud.isRemote(.ollama, address: "http://192.168.1.20:11434/v1"))
    #expect(Cloud.isRemote(.custom, address: "http://127.0.0.1:9/v1") && Cloud.isRemote(.hermes, address: "http://127.0.0.1:8642/v1") && Cloud.isRemote(.claudeCode, address: "claude-code"))
    for p in Cloud.Provider.allCases where p != .onDevice && p != .custom { #expect(!p.defaultURL.isEmpty && p.keyPage != nil && p.group != nil) }
}

/// LordMouse's own pointer gets there before the press, and Stop still works while it is on its way.
@Test func nothingIsPressedBeforeThePointerIsThere() async {
    func agent(_ log: @escaping @Sendable (String) -> Void) -> Agent {
        let a = Agent(Cloud(.init(provider: .onDevice, model: "")))
        a.controls = [1: Control(role: "Button", label: "Bold", frame: CGRect(x: 10, y: 10, width: 60, height: 24))]
        a.onTarget = { _ in log("target") }
        a.hands = { c, _, _ in log("press"); return .worked("Pressed \(c.named)") }
        return a
    }
    nonisolated(unsafe) var seen: [String] = []
    let a = agent { seen.append($0) }
    a.arrive = { try? await Task.sleep(for: .milliseconds(50)); seen.append("arrived") }
    let d = await a.perform(.init(id: "1", name: "press", input: ["id": 1]), pid: -1)
    #expect(d.text == "Pressed Bold" && seen == ["target", "arrived", "press"], "\(seen)")

    nonisolated(unsafe) var stopped: [String] = []
    let b = agent { stopped.append($0) }
    b.arrive = { try? await Task.sleep(for: .seconds(5)) }
    let job = Task { await b.perform(.init(id: "1", name: "press", input: ["id": 1]), pid: -1) }
    try? await Task.sleep(for: .milliseconds(100)); job.cancel()
    let e = await job.value
    #expect(e.stop && !stopped.contains("press"), "\(stopped)")
}

/// A page that is one big canvas names nothing in it. Its title is no name for a spot, so a click there asks, even when the AI says it's harmless.
@Test(.asksAsUsual) func aClickOnAPageThatNamesNothingAsks() async {
    nonisolated(unsafe) var asked: [Engine.Question] = []
    let a = Agent(Cloud(.init(provider: .onDevice, model: "")))
    a.confirm = { q in asked.append(q); return false }
    a.under = { _, _ in Control(role: "WebArea", label: "My drawing - Editor") }
    let d = await a.atPoint(CGPoint(x: 50, y: 50), drag: nil, from: nil, said: "Zoom in", right: false, count: 1, pid: -1)
    #expect(d.stop && asked.count == 1 && asked[0].detail?.contains("can't tell what is there") == true, "\(asked)")
    #expect(Agent.nameAt(Control(role: "WebArea", label: "My drawing")) == nil && Agent.placeAt(Control(role: "WebArea", label: "My drawing")) == "My drawing")
    #expect(Agent.nameAt(Control(role: "Button", label: "Zoom in")) == "Zoom in")
}

/// Words that make no sense as a request are not guessed at, and are neither a question nor something that worked.
@Test func whatMakesNoSenseIsNotGuessedAt() async {
    let a = Agent(Cloud(.init(provider: .onDevice, model: "")))
    let d = await a.perform(.init(id: "1", name: "finish", input: ["success": false, "unclear": true, "message": "I heard “flanders window shoe”. What did you mean?"]), pid: -1)
    guard case .answer = d.outcome else { Issue.record("\(String(describing: d.outcome))"); return }
    #expect(a.unclear && !a.waiting && d.stop)
    _ = await a.perform(.init(id: "2", name: "finish", input: ["success": true, "message": "Done."]), pid: -1)
    #expect(!a.unclear)
}

/// An AI that says LordMouse's tools aren't there is told once that they are, and believed after that.
@Test func anAIThatThinksItHasNoToolsIsToldOnce() async {
    let a = Agent(Cloud(.init(provider: .onDevice, model: "")))
    let says = Cloud.Call(id: "1", name: "finish", input: ["success": false, "message": "The press tool wasn’t available, so I couldn’t do it."])
    let first = await a.perform(says, pid: -1), second = await a.perform(says, pid: -1)
    #expect(!first.stop && first.error && first.text.contains("is available to you") && second.stop)
    #expect(Agent.saysNoTools("I don't have access to those tools.") && !Agent.saysNoTools("That tool isn't in this toolbar.") && !Agent.saysNoTools("The page isn't available."))
}
