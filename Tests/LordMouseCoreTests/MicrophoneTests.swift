import AVFoundation
import Testing
@testable import LordMouseCore

@Test func aMadeUpFormatIsNotAMicrophone() {
    let offered = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    #expect(!Voice.canListen(offered, hardware: (0, 0)))           // what a Mac mini with no microphone reports
    #expect(!Voice.canListen(offered, hardware: (48000, 1)))       // another microphone was just picked
    #expect(Voice.canListen(offered, hardware: (44100, 1)))
}

/// Runs only on a Mac with no microphone, so it never listens. Without the check, this ends the whole test run.
@Test(.enabled(if: !Voice.hasMicrophone)) func listeningWithoutAMicrophoneSaysSo() {
    #expect(throws: Voice.Problem.self) { try Voice().startMicrophone() }
    #expect(throws: Voice.Problem.self) { try Wake().start() }
}

/// A second tap on the same node ends the whole test run, so getting to the end means the first one was taken away. Uses no microphone.
@Test func aMicrophoneThatWontStartLeavesNothingBehind() throws {
    struct Busy: Error {}
    let engine = AVAudioEngine(), node = engine.mainMixerNode, f = node.outputFormat(forBus: 0)
    guard f.sampleRate > 0, f.channelCount > 0 else { return }      // a Mac with no sound at all
    for _ in 0..<2 { #expect(throws: Busy.self) { try Voice.tap(node, buffer: 1024, format: f, start: { throw Busy() }) { _, _ in } } }
    try Voice.tap(node, buffer: 1024, format: f, start: {}) { _, _ in }
    node.removeTap(onBus: 0)
}
