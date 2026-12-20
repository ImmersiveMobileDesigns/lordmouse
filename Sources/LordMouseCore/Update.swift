import CryptoKit
import Foundation
import Security

/// Finds new versions on GitHub and installs them in place.
/// Only an app signed by the same Developer ID team, with the same identifier, and newer than this one, is ever installed.
/// Checks happen only when the person asks, or once a day if they said yes to automatic checks.
public enum Update {
    public static let team = "4823JH4ZU8"
    public static let bundleID = "app.lordmouse.mac"
    static let api = URL(string: "https://api.github.com/repos/ImmersiveMobileDesigns/lordmouse/releases/latest")!

    public struct Release: Sendable, Equatable {
        public let version: String
        public let notes: String
        public let download: URL
        public let sha256: String?
        public let page: URL
    }

    public static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// nil: not asked yet.
    public static var automatic: Bool? {
        get { UserDefaults.standard.object(forKey: "update.auto") as? Bool }
        set { UserDefaults.standard.set(newValue, forKey: "update.auto") }
    }
    public static var lastCheck: Date? {
        get { UserDefaults.standard.object(forKey: "update.last") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "update.last") }
    }
    public static var due: Bool { automatic == true && Date().timeIntervalSince(lastCheck ?? .distantPast) > 20 * 3600 }

    /// "0.1.10" is newer than "0.1.9".
    public static func newer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 } }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    /// The newest release, if it's newer than this copy.
    public static func check() async throws -> Release? {
        var req = URLRequest(url: api, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("LordMouse/\(current)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("GitHub didn't answer. Try again later.") }
        lastCheck = Date()
        guard let r = parse(data), newer(r.version, than: current) else { return nil }
        return r
    }

    static func parse(_ data: Data) -> Release? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = o["tag_name"] as? String, o["draft"] as? Bool != true, o["prerelease"] as? Bool != true,
              let assets = o["assets"] as? [[String: Any]] else { return nil }
        // The versioned file first, else the one the website links to.
        let dmg = assets.first { ($0["name"] as? String)?.hasPrefix("LordMouse-") == true && ($0["name"] as? String)?.hasSuffix(".dmg") == true }
            ?? assets.first { $0["name"] as? String == "LordMouse.dmg" }
        guard let dmg, let link = (dmg["browser_download_url"] as? String).flatMap(URL.init), link.scheme == "https",
              link.host == "github.com" || link.host?.hasSuffix(".githubusercontent.com") == true else { return nil }
        let digest = (dmg["digest"] as? String).flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)) : nil }
        let page = (o["html_url"] as? String).flatMap(URL.init) ?? URL(string: "https://github.com/ImmersiveMobileDesigns/lordmouse/releases")!
        return Release(version: tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV")), notes: (o["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                       download: link, sha256: digest, page: page)
    }

    /// Downloads, checks and puts the new app where this one is. Returns where it went; the caller relaunches.
    public static func install(_ r: Release, progress: @escaping @Sendable (String) -> Void = { _ in }) async throws -> URL {
        let here = Bundle.main.bundleURL
        guard here.pathExtension == "app" else { throw Failure("This copy of LordMouse isn't an app bundle, so it can't update itself.") }
        guard FileManager.default.isWritableFile(atPath: here.deletingLastPathComponent().path), FileManager.default.isWritableFile(atPath: here.path) else {
            throw Failure("LordMouse can't replace itself where it is. Download the new version from the website instead.")
        }
        progress("Downloading \(r.version)…")
        var req = URLRequest(url: r.download, timeoutInterval: 120)
        req.setValue("LordMouse/\(current)", forHTTPHeaderField: "User-Agent")
        let (file, response) = try await URLSession.shared.download(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("The download didn't work. Try again later.") }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("lordmouse-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let dmg = work.appendingPathComponent("LordMouse.dmg")
        try FileManager.default.moveItem(at: file, to: dmg)
        if let want = r.sha256 {
            let got = SHA256.hash(data: try Data(contentsOf: dmg, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
            guard got == want.lowercased() else { throw Failure("The download was damaged, so nothing was changed.") }
        }
        progress("Checking it…")
        let mount = work.appendingPathComponent("mnt")
        try run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path])
        defer { _ = try? run("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }
        let found = mount.appendingPathComponent("LordMouse.app")
        try verify(found, version: r.version)
        // Copy beside the old one, check the copy again, then swap.
        let staged = here.deletingLastPathComponent().appendingPathComponent(".LordMouse-\(r.version)-\(UUID().uuidString.prefix(6)).app")
        try run("/usr/bin/ditto", [found.path, staged.path])
        do { try verify(staged, version: r.version) } catch { try? FileManager.default.removeItem(at: staged); throw error }
        progress("Installing…")
        _ = try FileManager.default.replaceItemAt(here, withItemAt: staged, backupItemName: nil, options: [])
        return here
    }

    /// Signed by our team as LordMouse, intact, and the version the release says.
    public static func verify(_ app: URL, version: String) throws {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { throw Failure("The new version isn't a LordMouse app, so nothing was changed.") }
        let rule = "anchor apple generic and identifier \"\(bundleID)\" and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"\(team)\""
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement else { throw Failure("Couldn't check the new version.") }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw Failure("The new version isn't signed by LordMouse's developer, so nothing was changed.")
        }
        let v = Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard v == version, newer(v, than: current) else { throw Failure("The new version doesn't match what was expected, so nothing was changed.") }
    }

    @discardableResult static func run(_ tool: String, _ args: [String]) throws -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        p.standardOutput = out; p.standardError = out
        try p.run(); p.waitUntilExit()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard p.terminationStatus == 0 else { throw Failure("Updating failed: \(text.split(separator: "\n").last ?? "")") }
        return text
    }

    public struct Failure: LocalizedError { public let errorDescription: String?; init(_ s: String) { errorDescription = s } }
}
