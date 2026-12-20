import AVFoundation
import Testing
@testable import LordMouseCore

/// How often a sound goes from clearly below zero to clearly above it, and its largest jump from one sample to the next: a click is one.
private func waves(_ s: [Float]) -> (ups: Int, jump: Float) {
    var ups = 0, below = true, jump: Float = 0
    for (i, x) in s.enumerated() {
        if below, x > 0.1 { ups += 1; below = false } else if x < -0.1 { below = true }
        if i > 0 { jump = max(jump, abs(x - s[i - 1])) }
    }
    return (ups, jump)
}

/// Speakers whose clock the test turns.
private final class ByHand: Live.Room {
    var length = 0, at = 0
    func open() {}
    func take() -> [Int16] { [] }
    func deaf() {}
    func play(_ pcm: [Int16]) { length += pcm.count }
    var played: Int { min(at, length) }
    func quiet() { length = 0; at = 0 }
    func close() {}
}

@Test func liveVoiceStopsAtOnceAndKnowsHowMuchWasHeard() throws {
    let r = ByHand()
    var m = Live.Mouth(r, now: 0)
    #expect(!m.busy && m.since(0) == nil)
    m.say("one", Live.tone(ms: 1000, level: 0.4))
    m.say("two", Live.tone(ms: 2000, level: 0.4))
    try m.goOn(0)
    #expect(m.busy && r.length <= Live.rate / 2 + Live.rate / 50, "it hands over only a little at a time")
    for ms in stride(from: 0, through: 1480, by: 20) { r.at = ms * 24; try m.goOn(Double(ms) / 1000) }
    #expect(m.level > 0.2)
    let cut = m.quiet()
    #expect(cut?.item == "two" && cut?.ms == 480)
    #expect(!m.busy && r.length == 0 && m.level == 0)
    #expect(m.quiet() == nil)
}

@Test func everythingLiveVoiceSaysReachesTheSpeakers() throws {
    let r = ByHand()
    var m = Live.Mouth(r, now: 0)
    for i in 0..<40 { m.say("a", Live.tone(ms: 150, level: 0.1)); r.at = i * 1000; try m.goOn(Double(i) / 10) }
    var now = 4.0
    while r.at < 144_000 { r.at += 2400; now += 0.1; try m.goOn(now) }
    #expect(r.length == 144_000 && !m.busy)
}

@Test func unpluggedSpeakersAreNoticedInLiveVoice() throws {
    var m = Live.Mouth(ByHand(), now: 0)
    m.say("one", Live.tone(ms: 1000, level: 0.4))
    try m.goOn(0)
    try m.goOn(3)
    #expect(throws: Live.Why.speaker) { try m.goOn(5) }
}

@Test(arguments: [0.0, 0.05, 0.3, 0.8] as [Float])
func liveVoiceDoesNotHearItselfAndCanBeTalkedOver(_ echo: Float) {
    var g = Live.Gate()
    // Speech goes up and down, and so does its echo.
    for i in 0..<500 {
        let voice = 0.12 + 0.08 * sin(Float(i) * 0.7)
        let itself = g.person(voice * echo * (0.8 + 0.2 * cos(Float(i) * 1.3)) + 0.002, over: 0.2)
        #expect(!itself, "it heard itself after \(i)")
    }
    // Somebody close to the microphone, louder than what comes back.
    let mine = max(echo * 0.2 * 2.2, 0.05)
    let heard = (0..<10).map { _ in g.person(mine, over: 0.2) }
    #expect(heard.contains(true))
}

@Test func turnedUpSpeakersFoolLiveVoiceOnce() {
    var g = Live.Gate()
    for _ in 0..<200 { _ = g.person(0.02, over: 0.2) }
    let fooled = (0..<20).map { _ in g.person(0.09, over: 0.2) }
    #expect(fooled.contains(true))
    g.wasEcho(); g.wasEcho()
    let again = (0..<200).map { _ in g.person(0.09, over: 0.2) }
    #expect(!again.contains(true))
}

/// The way to the speakers, with an engine that plays into memory: no sound card is used and nothing is heard.
@Test func liveSoundGoesThroughMacOSUnharmed() throws {
    let pipe = Live.Pipe(), e = AVAudioEngine(), f = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    try e.enableManualRenderingMode(.offline, format: f, maximumFrameCount: 480)
    let node = pipe.node()
    e.attach(node); e.connect(node, to: e.mainMixerNode, format: Live.Pipe.format)
    try e.start()
    let said = Live.tone(ms: 400, level: 0.5)
    pipe.put(said)
    let b = try #require(AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 480))
    var heard: [Float] = []
    func render(_ n: Int) throws { for _ in 0..<n { #expect(try e.renderOffline(480, to: b) == .success); heard += UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)) } }
    try render(50)
    e.stop()
    let w = waves(heard)
    #expect(w.ups == 132 && w.jump < 0.03, "330 waves a second for 0.4 seconds: \(w)")
    let power = heard.map { $0 * $0 }.reduce(0, +) / Float(heard.count), want = Live.loud(said) * Float(0.8).squareRoot()
    #expect(abs(power.squareRoot() - want) < 0.03, "\(power.squareRoot()) \(want)")
    #expect(pipe.played >= said.count)
    pipe.put(said); pipe.clear()
    #expect(pipe.played == 0)
    var out = [Float](repeating: 9, count: 100)
    pipe.fill(&out, 100)
    #expect(out.allSatisfy { $0 == 0 }, "silence at once")
}

@Test(arguments: [(48_000.0, 3), (44_100.0, 1), (16_000.0, 2), (24_000.0, 9)] as [(Double, UInt32)])
func anyMicrophoneFitsLiveVoice(_ rate: Double, _ channels: UInt32) throws {
    // More than two channels need a layout, as macOS gives them with the echo taken out.
    let layout = try #require(AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | channels))
    let f = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, interleaved: false, channelLayout: layout)
    let c = Live.Catch()
    #expect(c.nothing)
    var at = 0, all: [Int16] = []
    for _ in 0..<100 {
        let n = Int(rate / 100), b = try #require(AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(n)))
        b.frameLength = AVAudioFrameCount(n)
        for i in 0..<n { b.floatChannelData![0][i] = Float(sin(Double(at + i) * 440 * 2 * .pi / rate)) * 0.5; for k in 1..<max(1, Int(channels)) { b.floatChannelData![k][i] = 0.9 } }
        at += n
        c.hear(b); all += c.take()
    }
    #expect(!c.nothing && abs(all.count - Live.rate) < 100, "\(all.count)")
    // The tone starts all at once, and the converter rings from that for a moment. After it, there is no excuse.
    let w = waves(all.dropFirst(120).map { Float($0) / 32768 })
    #expect((437...440).contains(w.ups) && w.jump < 0.065, "a whole sound, with no click where two pieces meet: \(w)")
    #expect(abs(Live.loud(all) - 0.3535) < 0.01, "only the first channel is the person")
}

@Test func aMicrophoneThatGivesNothingIsNoticed() throws {
    let c = Live.Catch(), f = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    let b = try #require(AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 480)); b.frameLength = 480
    for i in 0..<480 { b.floatChannelData![0][i] = 0 }
    c.hear(b)
    #expect(c.nothing)
    b.floatChannelData![0][7] = 0.0001      // the hiss every microphone has
    c.hear(b)
    #expect(!c.nothing)
}
