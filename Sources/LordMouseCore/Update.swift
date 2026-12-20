import CryptoKit
import Foundation
import Security

/// Finds new versions on GitHub and installs them in place.
/// Only an app signed by the same Developer ID team, with the same identifier, and newer than this one, is ever installed.
/// Checks happen when the person asks, and once a day while automatic checks are on: from the start on a new Mac, otherwise after a yes.
public enum Update {
    public static let team = "4823JH4ZU8"
    public static let bundleID = "app.lordmouse.mac"
    static let api = URL(string: "https://api.github.com/repos/ImmersiveMobileDesigns/lordmouse/releases/latest")!

    public struct Release: Sendable, Equatable {
        public let version: String
        /// From the file's name, like the 9 in LordMouse-0.1.0-9.dmg. Tells two releases with the same version apart.
        public let build: String?
        public let notes: String
        public let download: URL
        public let sha256: String?
        public let page: URL

        /// The version as people should read it. The build number only shows when nothing else tells it from this copy.
        public var name: String { version == Update.current ? "\(version) (\(build ?? "?"))" : version }
        /// This copy's version, written the same way.
        public var mine: String { version == Update.current ? "\(Update.current) (\(Update.currentBuild))" : Update.current }
    }

    public static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    public static var currentBuild: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0" }

    /// nil: not asked yet.
    public static var automatic: Bool? {
        get { UserDefaults.standard.object(forKey: "update.auto") as? Bool }
        set { UserDefaults.standard.set(newValue, forKey: "update.auto") }
    }
    public static var lastCheck: Date? {
        get { UserDefaults.standard.object(forKey: "update.last") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "update.last") }
    }
    /// When it last tried by itself. It asks once an hour at most: GitHub may be out of reach, or limit how often one address asks.
    @MainActor private static var tried = Date.distantPast
    @MainActor public static var due: Bool { isDue(automatic, last: lastCheck, tried: tried) }
    /// A time that is still to come was written while the clock was wrong, and holds nothing up.
    static func isDue(_ automatic: Bool?, last: Date?, tried: Date, now: Date = Date()) -> Bool {
        automatic == true && abs(now.timeIntervalSince(last ?? .distantPast)) > 20 * 3600 && abs(now.timeIntervalSince(tried)) > 3600
    }
    /// The daily check.
    @MainActor public static func checkByItself() async throws -> Release? { tried = Date(); return try await check() }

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

    /// The same version can come out again with a higher build number. Without a build number, only the version counts.
    public static func newer(_ version: String, build: String?, than mine: (version: String, build: String)) -> Bool {
        if newer(version, than: mine.version) { return true }
        guard let build, !newer(mine.version, than: version) else { return false }
        return newer(build, than: mine.build)
    }

    /// The newest release, if it's newer than this copy.
    public static func check() async throws -> Release? {
        var req = URLRequest(url: api, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("LordMouse/\(current)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("GitHub didn't answer. Try again later.") }
        lastCheck = Date()
        guard let r = parse(data), newer(r.version, build: r.build, than: (current, currentBuild)) else { return nil }
        return r
    }

    static func parse(_ data: Data) -> Release? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = o["tag_name"] as? String, o["draft"] as? Bool != true, o["prerelease"] as? Bool != true,
              let assets = o["assets"] as? [[String: Any]] else { return nil }
        let version = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        func build(_ a: [String: Any]) -> String? {
            guard let name = a["name"] as? String, name.hasPrefix("LordMouse-\(version)-"), name.hasSuffix(".dmg") else { return nil }
            let b = name.dropFirst("LordMouse-\(version)-".count).dropLast(".dmg".count)
            return !b.isEmpty && b.allSatisfy { $0.isASCII && $0.isNumber } ? String(b) : nil
        }
        // The highest build: an earlier one may still be there, in any order. Then a file with only a version, else the one the website links to.
        let dmg = assets.filter { build($0) != nil }.max { newer(build($1)!, than: build($0)!) }
            ?? assets.first { ($0["name"] as? String)?.hasPrefix("LordMouse-") == true && ($0["name"] as? String)?.hasSuffix(".dmg") == true }
            ?? assets.first { $0["name"] as? String == "LordMouse.dmg" }
        guard let dmg, let link = (dmg["browser_download_url"] as? String).flatMap(URL.init), link.scheme == "https",
              link.host == "github.com" || link.host?.hasSuffix(".githubusercontent.com") == true else { return nil }
        let digest = (dmg["digest"] as? String).flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)) : nil }
        let page = (o["html_url"] as? String).flatMap(URL.init) ?? URL(string: "https://github.com/ImmersiveMobileDesigns/lordmouse/releases")!
        return Release(version: version, build: build(dmg), notes: (o["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                       download: link, sha256: digest, page: page)
    }

    /// Downloads, checks and puts the new app where this one is. Returns where it went; the caller relaunches.
    /// `whenFree`: waits until LordMouse isn't at work, once the download is there.
    public static func install(_ r: Release, whenFree: @Sendable () async -> Void = {}, progress: @escaping @Sendable (String) -> Void = { _ in }) async throws -> URL {
        let here = Bundle.main.bundleURL
        guard here.pathExtension == "app" else { throw Failure("This copy of LordMouse isn't an app bundle, so it can't update itself.") }
        guard FileManager.default.isWritableFile(atPath: here.deletingLastPathComponent().path), FileManager.default.isWritableFile(atPath: here.path) else {
            throw Failure("LordMouse can't replace itself where it is. Download the new version from the website instead.")
        }
        progress(String(localized: "Downloading \(r.name)…"))
        var req = URLRequest(url: r.download, timeoutInterval: 120)
        req.setValue("LordMouse/\(current)", forHTTPHeaderField: "User-Agent")
        let (file, response) = try await URLSession.shared.download(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("The download didn't work. Try again later.") }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("lordmouse-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let dmg = work.appendingPathComponent("LordMouse.dmg")
        try FileManager.default.moveItem(at: file, to: dmg)
        try compare(dmg, r.sha256)
        await whenFree()
        progress(String(localized: "Checking it…"))
        let mount = work.appendingPathComponent("mnt")
        try run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path])
        defer { _ = try? run("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }
        let found = mount.appendingPathComponent("LordMouse.app")
        try verify(found, version: r.version, build: r.build)
        try swap(here, for: found, version: r.version, check: { try verify($0, version: r.version, build: r.build) }) { progress(String(localized: "Installing…")) }
        return here
    }

    /// The download is the file GitHub has. Without a checksum it isn't even opened: macOS would mount an image nobody has checked.
    static func compare(_ dmg: URL, _ want: String?) throws {
        guard let want else { throw Failure("GitHub didn't say what the download should be, so it couldn't be checked and nothing was changed. Download the new version from the website instead.") }
        let got = SHA256.hash(data: try Data(contentsOf: dmg, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard got == want.lowercased() else { throw Failure("The download was damaged, so nothing was changed.") }
    }

    /// Copies the new app beside the old one, checks the copy again, then swaps them. Whatever goes wrong, no copy stays behind: it is
    /// hidden and as big as the app, and each try would leave another. `replace`: tests put a failing one here.
    static func swap(_ here: URL, for new: URL, version: String, check: (URL) throws -> Void,
                     replace: (URL, URL) throws -> Void = { _ = try FileManager.default.replaceItemAt($0, withItemAt: $1, backupItemName: nil, options: []) }, ready: () -> Void = {}) throws {
        let staged = here.deletingLastPathComponent().appendingPathComponent(".LordMouse-\(version)-\(UUID().uuidString.prefix(6)).app")
        defer { try? FileManager.default.removeItem(at: staged) }          // after a good swap there is nothing left there
        try run("/usr/bin/ditto", [new.path, staged.path])
        try check(staged)
        ready()
        try replace(here, staged)
    }

    /// Our app, signed with our team's Developer ID.
    static let ours = "anchor apple generic and identifier \"\(bundleID)\" and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"\(team)\""
    enum Signature { case good, notNotarized, notOurs, noApp }
    /// Whether an app is whole, signed as `rule` says, and checked by Apple. The proof of that comes inside the app, so it needs no internet.
    static func signature(_ app: URL, rule: String = ours) throws -> Signature {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return .noApp }
        func keeps(_ rule: String) throws -> Bool {
            var requirement: SecRequirement?
            guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement else { throw Failure("Couldn't check the new version.") }
            return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode), requirement) == errSecSuccess
        }
        if try keeps(rule + " and notarized") { return .good }
        return try keeps(rule) ? .notNotarized : .notOurs          // only to say what is wrong with it
    }

    /// Signed by our team as LordMouse, notarized by Apple, intact, and the version and build the release says. Never an older one.
    public static func verify(_ app: URL, version: String, build: String?) throws {
        switch try signature(app) {
        case .good: break
        case .noApp: throw Failure("The new version isn't a LordMouse app, so nothing was changed.")
        case .notOurs: throw Failure("The new version isn't signed by LordMouse's developer, so nothing was changed.")
        case .notNotarized: throw Failure("Apple hasn't checked the new version, so nothing was changed. Try again later.")
        }
        let new = Bundle(url: app)
        let v = new?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let b = new?.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        guard v == version, build == nil || b == build, newer(v, build: b, than: (current, currentBuild)) else { throw Failure("The new version doesn't match what was expected, so nothing was changed.") }
    }

    @discardableResult static func run(_ tool: String, _ args: [String]) throws -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        p.standardOutput = out; p.standardError = out
        try p.run(); p.waitUntilExit()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard p.terminationStatus == 0 else { throw Failure("Updating failed: \(String(text.split(separator: "\n").last ?? ""))") }
        return text
    }

    public struct Failure: Telling, Sendable {
        let said: Said
        init(_ words: @autoclosure () -> String.LocalizationValue) { said = Said(words()) }
    }
}
