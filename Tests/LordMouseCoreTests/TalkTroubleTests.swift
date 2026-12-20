import AVFoundation
import Foundation
import Speech
import Testing
@testable import LordMouseCore

@Test func whatWasSaidWithTheShortcutHeldActsOrSaysWhyNot() {
    func trouble(_ t: String, _ sure: Float, _ peak: Float, muted: Bool = false) -> Talk.Trouble? { Talk.trouble(t, peak: peak, sure: sure, muted: muted) { $0 == "Open YouTube" } }
    // Loud enough, or quiet and well heard.
    #expect(trouble("Open YouTube", 0.45, 0.06) == nil && trouble("Play the second video", 0.9, 0.008) == nil)
    // Quiet and a guess: it shows the guess, and doesn't act on it.
    #expect(trouble("There you go", 0.42, 0.005) == .unsure("There you go"))
    #expect(Talk.Trouble.unsure("There you go").said.english.contains("“There you go”"))
    // A noise hardly ever comes out as "open" and a real name.
    #expect(trouble("Open YouTube", 0.55, 0.005) == nil && trouble("Open Yougoslavia", 0.55, 0.005) != nil)
    // What only holds it back always counts, in any language. A yes can let something risky go ahead, so it is no exception.
    for w in ["stop", "Wait.", "no", "नहीं"] { #expect(trouble(w, 0.42, 0.005) == nil, "\(w)") }
    #expect(trouble("yes", 0.5, 0.005) != nil)
    // No words: a dead microphone, a quiet one, or nothing said.
    #expect(trouble("", 1, 0.0001) == .dead && trouble("", 1, 0.006) == .quiet && trouble(" ", 1, 0.2) == .noWords && trouble("", 0, 0.2, muted: true) == .dead)
    #expect(Talk.Trouble.dead.isTheMicrophone && !Talk.Trouble.noWords.isTheMicrophone)
    // The older recogniser doesn't always say how sure it is.
    #expect(trouble("Play the second video", 0, 0.005) == nil)
    #expect(Talk.speaksQuietly("open", peak: 0.006) && !Talk.speaksQuietly("open", peak: 0.05) && !Talk.speaksQuietly("", peak: 0.006))
}

@Test func whatTheySayOverItsVoiceCounts() {
    let saying = "The report has nine pages and was written by the sales team in March."
    for heard in ["open Calculator please", "scroll down to the prices"] { #expect(Talk.isTheirs(heard, over: saying), "\(heard)") }
    // Its own words, also misheard, and too little to tell.
    for heard in ["the report has nine pages", "report has nice pages and was", "written by the sale team", "open", "yes", "nine wages", ""] { #expect(!Talk.isTheirs(heard, over: saying), "\(heard)") }
    #expect(Talk.theirs("The report has nine pages open Calculator instead please", over: saying) == "open Calculator instead please")
    #expect(Talk.theirs("The report has nine pages and was written by", over: saying) == nil)
    #expect(!Talk.isTheirs("open Calculator please", over: ""))
    for (said, asks, yes) in [("yes", "Press Delete basket?", true), ("Press delete basket, yes.", "Press Delete basket?", true), ("yes", "Press Yes, send it?", false), ("press delete basket", "Press Delete basket?", false), ("no", "Press Delete basket?", false)] {
        #expect(Talk.yesOver(said, asks) == yes, "\(said)")
    }
}

@Test func aPlainCommandIsDoneAtOnce() {
    for s in ["Next tab.", "scroll down", "stop scrolling", "keep scrolling", "switch to tab 3"] { #expect(Quick.atOnce(s), "\(s)") }
    // More may follow that changes what it means, or it asks first.
    for s in ["minimize", "mute", "volume up", "close this tab", "switch to Chrome", "click", "open Notepad", "open a new tab", "reopen the last closed tab", "scroll down and click Save", "yes", "", "release", "let go"] { #expect(!Quick.atOnce(s), "\(s)") }
}

@Test func aResultStaysAsLongAsItTakesToRead() {
    #expect(Reading.time([.worked("Opened Notes.")], waiting: false, offer: false) == 6)
    #expect(Reading.time([.stopped], waiting: false, offer: false) == 8)
    #expect(Reading.time([.answer(Said(verbatim: String(repeating: "a", count: 100)))], waiting: false, offer: false) == 17)
    #expect(Reading.time([.answer(Said(verbatim: String(repeating: "a", count: 9000)))], waiting: false, offer: false) == 180)
    #expect(Reading.time([.answer("Which one?")], waiting: true, offer: false) == 120)
    #expect(Reading.time([.worked("Done.")], waiting: false, offer: true) == 40)
}

/// Sound that is made up here, and a microphone that is none.
private func sound(_ loud: Float, _ seconds: Double = 0.1) -> AVAudioPCMBuffer {
    let f = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!, n = AVAudioFrameCount(16000 * seconds)
    let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: n)!
    b.frameLength = n
    for i in 0..<Int(n) { b.floatChannelData![0][i] = loud }
    return b
}

@Test func whatIsHeardBeforeItIsReadyWaitsAndIsDroppedByATap() async throws {
    let v = Voice()
    nonisolated(unsafe) var opened = 0
    v.pretendMicrophone = { opened += 1 }
    try v.warm(); try v.warm()
    #expect(opened == 1)
    v.feed(sound(0.2)); v.feed(sound(0.1))
    #expect(v.peak == 0)      // it counts once it belongs to a phrase
    v.join()
    #expect(abs(v.peak - 0.2) < 0.001)
    // Split off and joined again, it is still the same phrase.
    v.split(); v.feed(sound(0.05)); v.join()
    #expect(abs(v.peak - 0.2) < 0.001)
    await v.cancel()
    #expect(v.peak == 0)
    try v.warm()
    #expect(opened == 2)
    await v.cancel()
    // No microphone: it says so, and nothing is left waiting.
    v.pretendMicrophone = { throw Voice.Problem.microphone }
    #expect(throws: Voice.Problem.self) { try v.warm() }
    v.pretendMicrophone = {}
    try v.warm(); await v.cancel()
}

@Test func onlyTheNewestSecondsWait() {
    var h = Held()
    for i in 0..<120 { h.add(sound(Float(i))) }
    #expect(abs(h.seconds - Held.most) < 0.2 && h.sound.last?.floatChannelData?[0][0] == 119)
}

/// Esc while the recogniser is still being made ready: it isn't left listening, and what is said next isn't handed to it.
@Test func aListenerCancelledWhileItIsMadeReadyDoesNotStay() async throws {
    guard #available(macOS 26, *), !Voice.older, await Voice.files() == .here else { return }
    let v = Voice()
    v.pretendMicrophone = {}
    for wait in [0, 5, 30, 100] {
        let first = Task { try? await v.begin() }
        try await Task.sleep(for: .milliseconds(wait))
        await v.cancel()
        try v.warm(); v.feed(sound(0.2))      // pressed again
        await first.value
        // Where it was ready before the cancel, that ended it.
        #expect(!v.isReady && v.peak == 0, "after \(wait) ms")
        await v.cancel()
    }
    try await v.begin(); #expect(v.isReady); await v.cancel(); #expect(!v.isReady)
}

/// A conversation that closes ends the listener, and so does its own loop as it stops: both at the same moment. That crashed LordMouse on 29 December 2026.
@Test func aListenerCanBeEndedFromTwoPlacesAtOnce() async {
    guard #available(macOS 26, *) else { return }
    for _ in 0..<3000 {
        let l = Listener26()
        l.input = AsyncStream<AnalyzerInput>.makeStream().continuation
        await withTaskGroup(of: Void.self) { g in for _ in 0..<4 { g.addTask { await l.cancel() } } }
        #expect(l.input == nil)
    }
}
