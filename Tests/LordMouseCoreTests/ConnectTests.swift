import CryptoKit
import Foundation
import Testing
@testable import LordMouseCore

@Suite(.serialized) struct ConnectTests {
    let helper = "/Applications/LordMouse.app/Contents/MacOS/lordmouse-mcp"

    func home() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("lm-connect-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    @Test func jsonKeepsEverythingElse() throws {
        let h = try home(); Connect.home = h
        let f = h.appendingPathComponent(".cursor/mcp.json")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #"{"mcpServers":{"other":{"command":"x"}},"theme":"dark"}"#.write(to: f, atomically: true, encoding: .utf8)
        #expect(Connect.installed(.cursor))
        #expect(!Connect.connected(.cursor))
        try Connect.connect(.cursor, helper: helper)
        #expect(Connect.connected(.cursor))
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: f)) as! [String: Any]
        let servers = root["mcpServers"] as! [String: Any]
        #expect(servers["other"] != nil && root["theme"] as? String == "dark")
        #expect((servers["lordmouse"] as! [String: Any])["command"] as? String == helper)
        #expect(FileManager.default.fileExists(atPath: f.path + ".before-lordmouse"))
        try Connect.disconnect(.cursor)
        #expect(!Connect.connected(.cursor))
        #expect(((try JSONSerialization.jsonObject(with: Data(contentsOf: f)) as! [String: Any])["mcpServers"] as! [String: Any])["other"] != nil)
    }

    @Test func eachAppsShape() throws {
        let h = try home(); Connect.home = h
        try Connect.connect(.vsCode, helper: helper)
        try Connect.connect(.openCode, helper: helper)
        try Connect.connect(.claudeDesktop, helper: helper)
        let vs = try JSONSerialization.jsonObject(with: Data(contentsOf: h.appendingPathComponent("Library/Application Support/Code/User/mcp.json"))) as! [String: Any]
        #expect(((vs["servers"] as! [String: Any])["lordmouse"] as! [String: Any])["type"] as? String == "stdio")
        let oc = try JSONSerialization.jsonObject(with: Data(contentsOf: h.appendingPathComponent(".config/opencode/opencode.json"))) as! [String: Any]
        #expect(((oc["mcp"] as! [String: Any])["lordmouse"] as! [String: Any])["command"] as? [String] == [helper, "--client", "OpenCode"])
        #expect(Connect.connected(.claudeDesktop))
    }

    @Test func tomlForCodex() throws {
        let h = try home(); Connect.home = h
        let f = h.appendingPathComponent(".codex/config.toml")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        let before = "model = \"gpt-5\"\n\n[mcp_servers.other]\ncommand = \"x\"\n"
        try before.write(to: f, atomically: true, encoding: .utf8)
        try Connect.connect(.codex, helper: helper)
        try Connect.connect(.codex, helper: helper)          // twice gives one entry
        let text = try String(contentsOf: f, encoding: .utf8)
        #expect(text.components(separatedBy: "[mcp_servers.lordmouse]").count == 2)
        #expect(text.contains("[mcp_servers.other]") && text.contains("model = \"gpt-5\""))
        #expect(text.contains("args = [\"--client\", \"Codex\"]"))
        try Connect.disconnect(.codex)
        #expect(try String(contentsOf: f, encoding: .utf8) == before)           // back exactly as it was
    }

    @Test func brokenFilesAreLeftAlone() throws {
        let h = try home(); Connect.home = h
        let f = h.appendingPathComponent(".cursor/mcp.json")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "not json {".write(to: f, atomically: true, encoding: .utf8)
        #expect(throws: (any Error).self) { try Connect.connect(.cursor, helper: helper) }
        #expect(try String(contentsOf: f, encoding: .utf8) == "not json {")
    }
}

@Test func updates() {
    #expect(Update.newer("0.1.10", than: "0.1.9"))
    #expect(Update.newer("v0.2", than: "0.1.9"))
    #expect(!Update.newer("0.1.0", than: "0.1.0"))
    #expect(!Update.newer("0.1.0", than: "0.1.1"))           // never back
    #expect(Update.newer("1.0", than: "0.9.9"))
    let json = #"""
    {"tag_name":"v0.1.1","draft":false,"prerelease":false,"body":"Faster.","html_url":"https://github.com/ImmersiveMobileDesigns/lordmouse/releases/tag/v0.1.1",
     "assets":[{"name":"LordMouse.dmg","browser_download_url":"https://github.com/ImmersiveMobileDesigns/lordmouse/releases/download/v0.1.1/LordMouse.dmg"},
               {"name":"LordMouse-0.1.1.dmg","digest":"sha256:ABC","browser_download_url":"https://github.com/ImmersiveMobileDesigns/lordmouse/releases/download/v0.1.1/LordMouse-0.1.1.dmg"}]}
    """#
    let r = Update.parse(Data(json.utf8))
    #expect(r?.version == "0.1.1" && r?.sha256 == "ABC" && r?.download.lastPathComponent == "LordMouse-0.1.1.dmg")
    #expect(Update.parse(Data(json.replacingOccurrences(of: "https://github.com", with: "https://evil.example").utf8)) == nil)
    #expect(Update.parse(Data(json.replacingOccurrences(of: "\"prerelease\":false", with: "\"prerelease\":true").utf8)) == nil)
}

@Test func wakePhrase() {
    #expect(Wake.starts("Hey, Lord Mouse, open Safari", with: "Hey LordMouse"))
    #expect(Wake.starts("hey lordmouse", with: "Hey LordMouse"))
    #expect(Wake.starts("Okay LordMouse turn on dark mode", with: "Hey LordMouse"))
    #expect(Wake.starts("Lord Mouse, stop", with: "Hey LordMouse"))
    #expect(!Wake.starts("hey there how are you", with: "Hey LordMouse"))
    #expect(!Wake.starts("the lord of the rings", with: "Hey LordMouse"))
    #expect(Wake.rest("Hey, Lord Mouse, open Safari.", after: "Hey LordMouse") == "open Safari")
    #expect(Wake.rest("Hey LordMouse open Safari", after: "Hey LordMouse") == "open Safari")
    #expect(Wake.rest("Hey Lord Mouse", after: "Hey LordMouse") == "")
    #expect(Wake.starts("Computer, next slide", with: "Computer"))
    #expect(Wake.rest("Computer, next slide", after: "Computer") == "next slide")
}

@Test func wakeGivesUpEarly() {
    #expect(Wake.compatible("", with: "Hey LordMouse"))
    #expect(Wake.compatible("Hey, l", with: "Hey LordMouse"))
    #expect(Wake.compatible("Hey Lord", with: "Hey LordMouse"))
    #expect(Wake.compatible("Hey Lord Mouse open Saf", with: "Hey LordMouse"))
    #expect(!Wake.compatible("Hey there", with: "Hey LordMouse"))
    #expect(!Wake.compatible("Open the door", with: "Hey LordMouse"))
}

@Test func screenMemory() {
    let f = FileManager.default.temporaryDirectory.appendingPathComponent("lm-recall-\(UUID().uuidString).sqlite")
    let r = Recall(file: f)
    defer { r.clear() }
    r.add("Solar panels on a south-facing roof make the most power. Prices fell 12% this year.", title: "Solar guide", app: "Safari", site: "example.com", at: Date().addingTimeInterval(-3600))
    r.add("Meeting notes: ship the café menu on Friday.", title: "Notes", app: "Notes")
    #expect(r.search("solar").first?.title == "Solar guide")
    #expect(r.search("pan").first?.app == "Safari")                       // words match from their start
    #expect(r.search("cafe").first?.app == "Notes")                       // accents don't matter
    #expect(r.search("\"south facing roof\"").count == 1)
    #expect(r.search("roof facing south\"").count == 1)                   // a stray quote is harmless
    #expect(r.search("solar friday").isEmpty)
    #expect(r.search("NOT OR AND * ( )").isEmpty)                         // search words can't break the query
    #expect(r.search("solar").first?.snippet.contains("«Solar»") == true)
    r.forget(since: Date().addingTimeInterval(-60))
    #expect(r.count == 1)
    #expect(Recall.isPrivate("Google — Private Browsing"))
    #expect(Recall.isPrivate("New Tab - Google Chrome (Incognito)"))
    #expect(!Recall.isPrivate("Privacy policy"))
    #expect(Language.instant("search my screen memory for solar panels") == .recall("solar panels"))
    #expect(Language.instant("find “café menu” in screen memory") == .recall("café menu"))
}

@Test func phoneMessagesAreSealed() {
    let p = Relay.Pairing.fresh()
    #expect(p.room.count >= 22)
    let phone = P256.KeyAgreement.PrivateKey()
    let k = Relay.deviceKey(p, "abcdefgh", phone.publicKey.x963Representation)!
    // The phone works out the same key from the Mac's public key in the QR code.
    let theirs = try! phone.sharedSecretFromKeyAgreement(with: p.mac.publicKey)
        .hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(p.room.utf8), sharedInfo: Data("lordmouse/1 device abcdefgh".utf8), outputByteCount: 32)
    #expect(k == theirs)
    let aad = Relay.aad(p, "p2m", "abcdefgh")
    let sealed = Relay.seal(["t": "do", "request": "open Safari"], with: k, aad)!
    let text = String(data: try! JSONSerialization.data(withJSONObject: sealed), encoding: .utf8)!
    #expect(!text.contains("Safari"))                                                  // the relay can't read it
    #expect(Relay.open(sealed, with: k, aad)?["request"] as? String == "open Safari")
    #expect(Relay.open(sealed, with: k, Relay.aad(p, "m2p", "abcdefgh")) == nil)      // can't be bounced back the other way
    #expect(Relay.open(sealed, with: p.key, aad) == nil)                               // the QR code's key alone can't open it
    let other = Relay.deviceKey(p, "abcdefgh", P256.KeyAgreement.PrivateKey().publicKey.x963Representation)!
    #expect(Relay.open(sealed, with: other, aad) == nil)                               // nor can another phone
    var bad = sealed; var c = Relay.unb64(bad["c"] as! String)!; c[0] ^= 1; bad["c"] = Relay.b64(c)
    #expect(Relay.open(bad, with: k, aad) == nil)                                      // nor a changed message
    let link = Relay.link(p, name: "Studio Mac").absoluteString
    #expect(link.hasPrefix("https://lordmouse.com/phone/#r=") && link.contains("&m="))
    #expect(Relay.check(Data([1, 2, 3])).count == 4)
}
