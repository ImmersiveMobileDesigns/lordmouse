import Foundation
import Testing
@testable import LordMouseCore

/// What is checked before a new version takes this one's place. Nothing is downloaded, and the apps here are made by the test or only looked at.
struct UpdateTests {
    private let fm = FileManager.default
    private func folder() throws -> URL {
        let u = fm.temporaryDirectory.appendingPathComponent("lm-update-\(UUID().uuidString)")
        try fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private func app(_ name: String, in dir: URL, _ words: String) throws -> URL {
        let a = dir.appendingPathComponent(name)
        try fm.createDirectory(at: a.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try words.write(to: a.appendingPathComponent("Contents/words"), atomically: true, encoding: .utf8)
        return a
    }
    private struct No: Error {}

    @Test func nothingIsLeftBehindWhenItCannotBeSwapped() throws {
        let dir = try folder(), from = try folder(); defer { try? fm.removeItem(at: dir); try? fm.removeItem(at: from) }
        let here = try app("LordMouse.app", in: dir, "old"), new = try app("LordMouse.app", in: from, "new")
        func words() throws -> String { try String(contentsOf: here.appendingPathComponent("Contents/words"), encoding: .utf8) }
        func there() throws -> [String] { try fm.contentsOfDirectory(atPath: dir.path) }
        // The copy is whole, and then the disk is full or the folder has changed.
        var copied = false
        #expect(throws: No.self) { try Update.swap(here, for: new, version: "9.9", check: { copied = fm.fileExists(atPath: $0.appendingPathComponent("Contents/words").path) }, replace: { _, _ in throw No() }) }
        #expect(try copied && there() == ["LordMouse.app"] && words() == "old")
        #expect(throws: No.self) { try Update.swap(here, for: new, version: "9.9", check: { _ in throw No() }) }
        #expect(try there() == ["LordMouse.app"] && words() == "old")
        // Not even the copying works.
        #expect(throws: (any Error).self) { try Update.swap(here, for: from.appendingPathComponent("Gone.app"), version: "9.9", check: { _ in }) }
        #expect(try there() == ["LordMouse.app"] && words() == "old")
        var ready = false
        try Update.swap(here, for: new, version: "9.9", check: { _ in }) { ready = true }
        #expect(try ready && there() == ["LordMouse.app"] && words() == "new")
    }

    @Test func aDownloadThatCannotBeComparedIsNotOpened() throws {
        let dir = try folder(); defer { try? fm.removeItem(at: dir) }
        let f = dir.appendingPathComponent("LordMouse.dmg"); try Data("abc".utf8).write(to: f)
        try Update.compare(f, "BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD")
        for (want, says) in [("00", "damaged"), (nil, "couldn't be checked")] {
            do { try Update.compare(f, want); Issue.record("it passed") } catch { #expect((error as? Update.Failure)?.said.english.contains(says) == true) }
        }
    }

    /// Calculator stands for an app with the right signature that Apple never notarized: apps that come with macOS aren't.
    @Test func anAppAppleNeverCheckedIsTurnedDown() throws {
        let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app"), its = "anchor apple generic and identifier \"com.apple.calculator\""
        #expect(try Update.signature(calculator, rule: its) == .notNotarized)
        #expect(try Update.signature(calculator) == .notOurs)
        #expect(throws: Update.Failure.self) { try Update.signature(calculator, rule: "no such rule") }
        let dir = try folder(); defer { try? fm.removeItem(at: dir) }
        #expect(try Update.signature(dir.appendingPathComponent("Gone.app")) == .noApp)
        // Signed by nobody in particular, with LordMouse's own name in it.
        let mine = dir.appendingPathComponent("LordMouse.app"), bin = mine.appendingPathComponent("Contents/MacOS")
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        try fm.copyItem(atPath: "/usr/bin/true", toPath: bin.appendingPathComponent("LordMouse").path)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": Update.bundleID, "CFBundleExecutable": "LordMouse", "CFBundlePackageType": "APPL"], format: .xml, options: 0).write(to: mine.appendingPathComponent("Contents/Info.plist"))
        try Update.run("/usr/bin/codesign", ["--force", "--sign", "-", mine.path])
        #expect(try Update.signature(mine) == .notOurs)
        do { try Update.verify(mine, version: "9.9", build: nil); Issue.record("it passed") } catch { #expect((error as? Update.Failure)?.said.english.contains("isn't signed by LordMouse's developer") == true) }
    }
}
