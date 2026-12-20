import Foundation
import Testing
@testable import LordMouseCore

@Test func onlyAMacWithoutLordMouseIsNew() {
    #expect(NewMac.isNew(kept: nil, file: false, folder: false) && NewMac.isNew(kept: [:], file: true, folder: false))
    #expect(NewMac.isNew(kept: ["NSWindow Frame x": 1, "AppleLanguages": ["en"], "com.apple.sound": 1], file: true, folder: false))
    // An older version, one single setting, settings that can't be read, and a History without settings.
    for key in ["launches", "didSetup", "ask", "requests"] { #expect(!NewMac.isNew(kept: [key: 1], file: true, folder: false), "\(key)") }
    #expect(!NewMac.isNew(kept: nil, file: true, folder: false) && !NewMac.isNew(kept: nil, file: false, folder: true))
}

/// On settings of the test's own: the names are the ones the app reads.
@Test func aNewMacStartsLikeANewPC() throws {
    // In a folder of its own: macOS leaves an empty file behind for settings that were taken away, and that would be in the person's Library.
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lm-newmac-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let name = folder.appendingPathComponent("settings").path, d = try #require(UserDefaults(suiteName: name))
    defer { d.removePersistentDomain(forName: name); d.synchronize(); try? FileManager.default.removeItem(at: folder) }
    NewMac.begin(d)
    let kept = try #require(d.persistentDomain(forName: name))
    #expect(kept.count == NewMac.choices.count && !NewMac.isNew(kept: kept, file: true, folder: false), "it happens once")
    for on in ["ai.sees", "ai.seesWhole", "sight.reads", "talk.keep", "wake.on", "mcp.on", "phone.on", "panel.capture", "touch.steady", "update.auto", "files.told", "tabs.reuse", "history.ai"] { #expect(kept[on] as? Bool == true, "\(on)") }
    #expect(Cloud.Provider(rawValue: kept["ai.provider"] as? String ?? "") == .claudeCode)
    #expect(Policy.Ask(rawValue: kept["ask"] as? String ?? "") == .sending && Policy.Pace(rawValue: kept["pace"] as? String ?? "") == .fast)
    // These stay a choice of their own, and so do the counts.
    for off in ["live.on", "live.pictures", "live.agreed", "recall.on", "behind", "usage.share", "didSetup"] { #expect(kept[off] == nil, "\(off)") }
    // Each name is one that the code really reads somewhere else.
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
    var all = ""
    for case let f as URL in FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)! where f.pathExtension == "swift" && f.lastPathComponent != "NewMac.swift" { all += try String(contentsOf: f, encoding: .utf8) }
    for k in NewMac.choices.keys where !k.hasPrefix("start.") { #expect(all.contains("forKey: \"\(k)\""), "\(k)") }
}

/// The app's own checks clear History: none runs without a folder of its own, also when it is shown.
@Test func noCheckRunsOnThePersonsOwnHistory() {
    for name in ["SELFTEST", "UITEST", "MOVETEST", "SETUPTEST", "PHONETEST", "MCPTEST", "FIRSTSTART"] {
        for shown in [[:], ["LORDMOUSE_SHOW": "1"]] {
            let e = shown.merging(["LORDMOUSE_" + name: "/tmp/x"]) { $1 }
            #expect(Pretended.checks(e) && Pretended.wouldTouchHistory(e) && Pretended.wouldTouchHistory(e.merging(["LORDMOUSE_TESTDATA": ""]) { $1 }), "\(e)")
            #expect(!Pretended.wouldTouchHistory(e.merging(["LORDMOUSE_TESTDATA": "/tmp/x/data"]) { $1 }), "\(e)")
        }
    }
    #expect(!Pretended.wouldTouchHistory([:]) && !Pretended.wouldTouchHistory(["LORDMOUSE_SHOW": "1", "LORDMOUSE_RELAY": "ws://127.0.0.1:9/"]), "the app itself")
}
