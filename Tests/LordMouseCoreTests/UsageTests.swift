import XCTest
@testable import LordMouseCore

final class UsageTests: XCTestCase {
    override func setUp() { Usage.sharing = nil }
    override func tearDown() { Usage.sharing = nil }

    func testCountsNothingUntilThePersonSaysYes() {
        Usage.count(.request)
        XCTAssertTrue(Usage.counts.isEmpty)
        Usage.sharing = true
        Usage.count(.request); Usage.count(.worked, by: 2)
        XCTAssertEqual(Usage.counts, ["request": 1, "worked": 2])
        Usage.sharing = false
        XCTAssertTrue(Usage.counts.isEmpty, "turning it off forgets the counts")
        XCTAssertNil(UserDefaults.standard.string(forKey: "usage.id"), "and the install ID")
    }

    /// `perform` counts every request. A second `.request` anywhere else counts somebody's requests twice, as the phone's were.
    func testOnlyOnePlaceCountsRequests() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/LordMouse").standardizedFileURL
        let files = try FileManager.default.contentsOfDirectory(at: app, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        let places = try files.reduce(0) { $0 + (try String(contentsOf: $1, encoding: .utf8)).components(separatedBy: "Usage.count(.request)").count - 1 }
        XCTAssertEqual(places, 1)
    }

    func testReportHoldsOnlyAnonymousFields() {
        Usage.sharing = true
        Usage.count(.request)
        let r = Usage.report(version: "0.1.0", os: .init(majorVersion: 27, minorVersion: 3, patchVersion: 1))
        XCTAssertEqual(Set(r.keys), ["id", "v", "os", "ai", "lang", "age", "sees", "speaks", "mcp", "guide", "counts"])
        XCTAssertNotNil(UUID(uuidString: r["id"] as? String ?? ""))
        XCTAssertEqual(r["os"] as? String, "27.3")
        XCTAssertEqual(r["counts"] as? [String: Int], ["request": 1])
        XCTAssertEqual(Usage.report(version: "0.1.0")["id"] as? String, r["id"] as? String, "the same Mac keeps its ID")
    }

    /// The stats server refuses counts with names it doesn't know, so its lists must match the app's.
    func testStatsServerKnowsEveryEventAndAI() throws {
        let worker = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../stats/worker.js")
        let js = try String(contentsOf: worker, encoding: .utf8)
        func names(_ pattern: String, in text: String) -> [String] {
            let r = try! NSRegularExpression(pattern: pattern)
            return r.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range(at: 1), in: text).map { String(text[$0]) } }
        }
        let events = try XCTUnwrap(js.range(of: #"const EVENTS = \[[^\]]*\]"#, options: .regularExpression).map { String(js[$0]) })
        XCTAssertEqual(names(#""([A-Za-z]+)""#, in: events), Usage.Event.allCases.map(\.rawValue))
        let ais = try XCTUnwrap(js.range(of: #"const AIS = \{[^}]*\}"#, options: .regularExpression).map { String(js[$0]) })
        XCTAssertEqual(names(#"([A-Za-z]+): ""#, in: ais), Cloud.Provider.allCases.map(\.rawValue))
    }

    func testSendsOnceADayAndKeepsNewCounts() async throws {
        guard ProcessInfo.processInfo.environment["LORDMOUSE_STATS_URL"] != nil else { throw XCTSkip("Set LORDMOUSE_STATS_URL to a test server to check sending.") }
        Usage.sharing = true
        Usage.count(.request, by: 3); Usage.count(.worked, by: 2); Usage.count(.spoken)
        await Usage.sendIfDue(version: "0.1.0")
        XCTAssertTrue(Usage.counts.isEmpty, "the server took them")
        XCTAssertNotNil(UserDefaults.standard.object(forKey: "usage.sent"))
        Usage.count(.request)
        await Usage.sendIfDue(version: "0.1.0")
        XCTAssertEqual(Usage.counts, ["request": 1], "not due again for 20 hours")
    }
}
