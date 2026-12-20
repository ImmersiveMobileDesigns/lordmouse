import AppKit
import Testing
@testable import LordMouseCore

/// What is on the clipboard after LordMouse pasted through it. On clipboards of the tests' own: the person's is neither read nor written.
@MainActor @Test func theirClipboardComesBackUnlessTheyCopiedSince() {
    let pb = NSPasteboard.withUniqueName(); defer { pb.releaseGlobally() }
    func pasted() -> ([NSPasteboardItem], Int) {
        let old = NSPasteboardItem(); old.setString("theirs", forType: .string)
        pb.clearContents(); pb.setString("LordMouse's", forType: .string)
        return ([old], pb.changeCount)
    }
    func now() -> String? { pb.string(forType: .string) }
    var (old, count) = pasted()
    Hands.giveBack(old, after: "LordMouse's", count: count, on: pb); #expect(now() == "theirs")
    // Copied meanwhile: words, and a picture, which has no words at all.
    (old, count) = pasted(); pb.clearContents(); pb.setString("newer", forType: .string)
    Hands.giveBack(old, after: "LordMouse's", count: count, on: pb); #expect(now() == "newer")
    (old, count) = pasted(); pb.clearContents(); pb.setData(Data([1, 2]), forType: .png)
    Hands.giveBack(old, after: "LordMouse's", count: count, on: pb); #expect(now() == nil && pb.data(forType: .png) == Data([1, 2]))
    // A clipboard tool wrote LordMouse's words once more: that is no copy of theirs.
    (old, count) = pasted(); pb.clearContents(); pb.setString("LordMouse's", forType: .string)
    Hands.giveBack(old, after: "LordMouse's", count: count, on: pb); #expect(now() == "theirs")
    // It was empty before.
    (_, count) = pasted(); Hands.giveBack([], after: "LordMouse's", count: count, on: pb); #expect(now() == nil)
}

/// Only what was spoken can have been heard wrong. What was typed is meant as it stands.
@Test func onlySpokenWordsArePutRight() {
    let a = Agent(Cloud(.init(provider: .onDevice, model: "")))
    a.spoken = false; #expect(a.asHeard().isEmpty)
    a.spoken = true; let told = a.asHeard()
    for part in ["type, send or search for", "in the language they spoke", "never touch what they spelled out", "which word you changed and what was heard", "ask first: call finish with waiting true", "unclear true"] { #expect(told.contains(part), "\(part)") }
}
