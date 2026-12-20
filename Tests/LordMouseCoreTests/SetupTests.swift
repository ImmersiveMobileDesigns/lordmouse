import Foundation
import Testing
@testable import LordMouseCore

@Test func setupOpensWhereItIsNeeded() {
    #expect(SetupStep.first(seen: false, canControl: false) == .tryIt)
    #expect(SetupStep.first(seen: false, canControl: true) == .tryIt)
    #expect(SetupStep.first(seen: true, canControl: false) == .permissions)
    #expect(SetupStep.first(seen: true, canControl: true) == .ai)
    #expect(SetupStep.allCases == [.tryIt, .permissions, .ai, .voice])
    #expect(SetupStep.tryIt.previous == nil && SetupStep.tryIt.next == .permissions && SetupStep.voice.next == nil)
}

@Test func setupComesBackByItselfOnlyUntilItIsClosed() {
    func opens(_ done: Bool, _ putOff: Bool, _ canControl: Bool) -> Bool { SetupStep.opensItself(done: done, putOff: putOff, canControl: canControl) }
    #expect(opens(false, false, false) && opens(false, false, true))      // the first time
    #expect(opens(true, false, false))                                    // macOS took the permission away
    #expect(!opens(true, false, true))                                    // all is well
    #expect(!opens(false, true, false) && !opens(true, true, false))      // "Set Up Later", or closed without the permission
}

@Test func setupGoesOnWhereItWasAfterAQuit() {
    func start(_ open: SetupStep?, done: Bool = false, putOff: Bool = false, canControl: Bool = false) -> SetupStep? {
        SetupStep.atStart(open: open, done: done, putOff: putOff, canControl: canControl)
    }
    for s in SetupStep.allCases { #expect(start(s) == s, "\(s)") }                                  // quit partway through
    #expect(start(.voice, canControl: true) == .voice)                                              // macOS asked for it after the microphone
    #expect(start(.permissions, putOff: true) == .permissions)                                      // put off before, then opened again from the menu
    #expect(start(.voice, done: true, canControl: true) == .voice)
}

@Test func setupThatWasPutOffStaysInTheMenu() {
    func start(done: Bool, putOff: Bool, canControl: Bool) -> SetupStep? { SetupStep.atStart(open: nil, done: done, putOff: putOff, canControl: canControl) }
    #expect(start(done: false, putOff: true, canControl: false) == nil && start(done: false, putOff: true, canControl: true) == nil)
    #expect(start(done: true, putOff: true, canControl: false) == nil)
    #expect(start(done: true, putOff: false, canControl: true) == nil)                              // finished, and all is well
    #expect(start(done: false, putOff: false, canControl: false) == .tryIt)                         // the very first start
    #expect(start(done: true, putOff: false, canControl: false) == .permissions)                    // macOS took the permission away
}

@Test func theFirstTryOnlyOpensThings() {
    let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app"), apps = ["calculator": calculator]
    for s in ["open Calculator", "Open calculator.", " open the calculator "] { #expect(FirstTry.understand(s, apps: apps) == .open(.app(calculator)), "\(s)") }
    #expect(FirstTry.understand("open apple.com", apps: apps) == .open(.web(URL(string: "https://apple.com")!)))
    if case .open(.folder(let u)) = FirstTry.understand("open Downloads", apps: apps) { #expect(u.lastPathComponent == "Downloads") } else { Issue.record("Downloads") }
    // Anything that would press, type, ask an AI or do a second thing waits.
    for s in ["", "press 7", "open Calculator then press 7", "type hello", "what's on my screen?", "open the blue one", "quit Calculator", "press command q"] { #expect(FirstTry.understand(s, apps: apps) == .later, "\(s)") }
    #expect(Finder_.Target.app(calculator).name == "Calculator" && Finder_.Target.web(URL(string: "https://apple.com/mac")!).name == "apple.com")
}

@Test func setupGoesOnOnlyWithAnAIThatWorks() {
    func choice(_ p: Cloud.Provider, model: String = "m", address: String = "http://127.0.0.1/v1", hasKey: Bool = true, works: Bool = true) -> Bool {
        SetupChoice(provider: p, model: model, address: address, hasKey: hasKey, works: works).ready
    }
    #expect(choice(.openAI))
    #expect(!choice(.openAI, works: false))          // the key hasn't been checked
    #expect(!choice(.openAI, hasKey: false))
    #expect(!choice(.openAI, model: " "))
    #expect(!choice(.custom, address: ""))
    #expect(choice(.ollama, hasKey: false))          // needs no key
    #expect(!choice(.ollama, hasKey: false, works: false))
}

@Test func nobodyGetsStuckWithoutAnAI() {
    func start(_ p: Cloud.Provider, hasKey: Bool = true, works: Bool = true) -> Cloud.Provider {
        SetupChoice.start(SetupChoice(provider: p, model: "m", address: "http://127.0.0.1/v1", hasKey: hasKey, works: works))
    }
    #expect(SetupChoice(provider: .onDevice, model: "", address: "", hasKey: false, works: false).ready)      // exact words need nothing
    #expect(start(.onDevice) == .onDevice)
    #expect(start(.claude) == .claude && start(.ollama, hasKey: false) == .ollama)                            // was working: stays chosen
    #expect(start(.openAI, hasKey: false) == .openAI && start(.claudeCode, works: false) == .claudeCode)      // has a problem: Setup is where it gets solved
}

@Test func theAIStepIsSkippedOnlyWhenThereIsNothingToDecide() {
    #expect(SetupStep.afterPermissions(onDevice: true, using: .onDevice) == .voice)
    #expect(SetupStep.afterPermissions(onDevice: false, using: .onDevice) == .ai)
    #expect(SetupStep.afterPermissions(onDevice: true, using: .claude) == .ai)
    #expect(SetupStep.afterPermissions(onDevice: false, using: .ollama) == .ai)
    // Back from Voice never lands on a step that wasn't shown.
    #expect(SetupStep.voice.back(skippedAI: true) == .permissions && SetupStep.voice.back(skippedAI: false) == .ai)
    #expect(SetupStep.ai.back(skippedAI: true) == .permissions && SetupStep.permissions.back(skippedAI: true) == .tryIt && SetupStep.tryIt.back(skippedAI: true) == nil)
}

@Test func systemSettingsIsOfferedOnlyWhereItHelps() {
    #expect(Brain.NotReady.allCases.filter(\.settingsHelp) == [.turnedOff, .gettingReady])
    for why in Brain.NotReady.allCases { Brain.$pretend.withValue(why) { #expect(Brain.notReady == why && Brain.problem == why.said) } }
}

/// No app has this number, so nothing is read or pressed.
private let nowhere: pid_t = -1

@Test(arguments: ["put the blue one in my basket", "what does this page say?"])
func wordingThatNeedsAnAISaysSo(_ request: String) async {
    let send = [Control(role: "Button", label: "Send")]
    await Brain.$pretend.withValue(.turnedOff) {
        let e = Engine()
        let (outcome, _, _) = await e.perform(request, pid: nowhere, controls: send)
        #expect(e.needsAI && !outcome.ok)
        #expect(outcome.message.contains("“press Send”") && outcome.message.hasSuffix(Brain.NotReady.turnedOff.said.text))
        // The next request starts afresh.
        _ = await e.run("number 3", pid: nowhere)
        #expect(!e.needsAI)
    }
}

@Test func otherFailuresDoNotAskForAnAI() async {
    await Brain.$pretend.withValue(.notSupported) {
        let e = Engine(), send = [Control(role: "Button", label: "Send", enabled: false)]
        for s in ["number 3", "press Send", "type hello", "double-click the blue one"] {
            let (outcome, _, _) = await e.perform(s, pid: nowhere, controls: send)
            #expect(!outcome.ok && !e.needsAI, "\(s): \(outcome.message)")
        }
        // The AI the person chose takes over, so there is one.
        e.canHandOver = true
        _ = await e.perform("put the blue one in my basket", pid: nowhere, controls: send)
        #expect(e.stuck && !e.needsAI)
    }
}
