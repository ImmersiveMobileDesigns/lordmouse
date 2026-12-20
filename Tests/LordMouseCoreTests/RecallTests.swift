import AppKit
import CryptoKit
import Testing
@testable import LordMouseCore

/// Screen memory. Every memory here is in a folder of its own, with a key that is only pretended.
@Suite(.serialized) struct RecallTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_500), hour = 3600.0, day = 86_400.0
    let now = Self.now, hour = Self.hour, day = Self.day

    /// A Keychain that can be told what to say.
    final class Chain: @unchecked Sendable {
        var kept: [String: Data] = [:], refuses = false, asked = 0
        var keys: RecallKeys {
            RecallKeys(read: { self.asked += 1; return self.refuses ? .refused : self.kept[$0].map(RecallKeys.Found.key) ?? .none },
                       make: { if self.refuses { return false }; self.kept[$0] = $1; return true }, drop: { self.kept[$0] = nil })
        }
    }
    final class Home {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lordmouse-seen-\(UUID().uuidString)")
        init() { try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: url) }
        var old: URL { url.appendingPathComponent("recall.sqlite") }
        var new: URL { url.appendingPathComponent("screen-memory.noindex/recall.sqlite") }
        /// The file as LordMouse wrote it before the rows were locked.
        func writeOld(_ rows: [(ago: Double, title: String, text: String)]) {
            let f = RecallFile(old, create: true, setup: """
                PRAGMA journal_mode=WAL; PRAGMA secure_delete=ON;
                CREATE VIRTUAL TABLE IF NOT EXISTS seen USING fts5(text, title, app UNINDEXED, site UNINDEXED, at UNINDEXED, tokenize='unicode61 remove_diacritics 2');
                """)!
            for r in rows { #expect(f.run("INSERT INTO seen(text, title, app, site, at) VALUES (?, ?, ?, ?, ?)", [r.text, r.title, "Notes", nil, RecallTests.now.timeIntervalSince1970 - r.ago])) }
            f.close()
        }
        func bytes() -> String { RecallFile.all(new).compactMap { FileManager.default.contents(atPath: $0) }.map { String(decoding: $0, as: UTF8.self) }.joined() }
    }
    func add(_ r: Recall, _ ago: Double, _ title: String, _ text: String) { r.add(text, title: title, app: "Notes", at: now - ago) }

    // MARK: finding

    @Test func itFindsWordsInAnyOrderNewestFirst() {
        let h = Home(), r = Recall(home: h.url)
        add(r, 9000, "Old", "Tomatoes by the wall, café at noon"); add(r, 5000, "Beans", "Beans by the gate"); add(r, 0, "New", "By the wall: more tomatoes, 7 of them")
        func find(_ q: String) -> [String] { r.search(q).map(\.title) }
        #expect(find("wall tomatoes") == ["New", "Old"])
        // The beginning of a word is enough, its middle isn't, and accents don't matter.
        #expect(find("toma") == ["New", "Old"] && find("matoes").isEmpty && find("cafe") == ["Old"] && find("CAFÉ") == ["Old"])
        // Quotes keep words together.
        #expect(find("\"by the wall\"") == ["New", "Old"] && find("\"wall by\"").isEmpty && find("“tomatoes by the wall”") == ["Old"])
        // The title counts, a digit counts, and signs alone find nothing.
        #expect(find("beans") == ["Beans"] && find("7") == ["New"] && find("?!").isEmpty && find("a").isEmpty)
        // Nothing asked for: the latest.
        #expect(find(" ") == ["New", "Beans", "Old"] && r.latest(limit: 1).map(\.title) == ["New"] && r.search("", stop: { true }).isEmpty)
        let hit = r.search("tomatoes")[1]
        #expect(r.full(hit.id) == "Tomatoes by the wall, café at noon" && hit.snippet == "«Tomatoes» by the wall, café at noon" && hit.app == "Notes" && hit.site == nil)
    }

    @Test func itFindsWordsInEveryLanguage() {
        let h = Home(), r = Recall(home: h.url)
        for (i, x) in ["Tomaten an der Mauer, Grüße", "दीवार के पास टमाटर", "壁のそばのトマト", "벽 옆의 토마토", "墙边的西红柿", "ปลูกมะเขือเทศข้างกำแพง", "الطَّماطِم بجانب الجدار"].enumerated() { add(r, Double(i) * 4000, String(i), x) }
        for (q, titles) in [("grusse", []), ("gruße", ["0"]), ("GRÜSS", []), ("mauer", ["0"]), ("टमाटर", ["1"]), ("दीवार टमा", ["1"]), ("トマト", ["2"]), ("토마토", ["3"]), ("西红柿", ["4"]), ("墙边", ["4"]), ("มะเขือเทศ", ["5"]), ("الطماطم", ["6"])] as [(String, [String])] {
            #expect(r.search(q).map(\.title) == titles, "\(q)")
        }
        // Inside a run of such letters too, and marked there.
        #expect(r.search("西红柿").first?.snippet == "墙边的«西红柿»" && r.search("มะเขือเทศ").first?.snippet == "ปลูก«มะเขือเทศ»ข้างกำแพง")
    }

    @Test func theSameWindowIsListedOnceForAWhile() {
        let h = Home(), r = Recall(home: h.url)
        for i in 0..<5 { add(r, Double(i) * 60, "Garden", "Tomatoes by the wall \(i)") }
        add(r, 3000, "Garden", "Tomatoes by the wall, before")
        #expect(r.search("tomatoes").count == 2 && r.latest().count == 2 && r.count == 6)
    }

    @Test func whatWasFoundIsMarked() {
        let t = "The Solar panels: solar, parasolar. Café"
        func marks(_ q: String) -> [String] { RecallFind.ranges(RecallFind.terms(q), in: t).map { String(t[$0]) } }
        #expect(marks("sol") == ["Solar", "solar"] && marks("sol solar") == ["Solar", "solar"] && marks("“solar panels”") == ["Solar panels"] && marks("cafe") == ["Café"] && marks("tree").isEmpty && marks("").isEmpty)
        #expect(Recall.found("panels", in: "🐭 panels") == [NSRange(location: 3, length: 6)])
        let long = String(repeating: "word ", count: 100) + "tomato" + String(repeating: " word", count: 100), s = RecallFind.excerpt(long, ["tomato"])
        #expect(s.hasPrefix("… word") && s.hasSuffix("…") && s.contains("«tomato»") && s.count < 210)
    }

    @Test func searchingALotDoesntTakeLong() {
        let h = Home(), r = Recall(home: h.url)
        // About five megabytes, over ten hours.
        let long = String(repeating: "The quick brown fox jumps over the lazy dog, again and again. ", count: 80)
        for i in 0..<1000 { add(r, Double(i) * 36, "Window \(i)", long + (i == 999 ? "Tomatoes" : "")) }
        let t = Date()
        #expect(r.search("tomatoes").count == 1)
        #expect(Date().timeIntervalSince(t) < 8)
    }

    // MARK: deleting

    @Test func oldWordsAreDeleted() {
        let h = Home(), r = Recall(home: h.url)      // for seven days, unless something else is set
        for ago in [0, day - 10, 6 * day, 8 * day] { add(r, ago, "\(Int(ago))", "Tomatoes by the wall") }
        r.prune(room: Recall.room, now: now)
        #expect(r.latest().map(\.title) == ["0", "\(Int(day - 10))", "\(Int(6 * day))"])
        // Too much for the disk: the oldest goes.
        for i in 1...20 { add(r, 700 * Double(i), "x\(i)", String(repeating: "tomato ", count: 200)) }
        r.prune(room: 10_000, now: now)
        let left = r.latest().map(\.title)
        #expect(left.first == "0" && left.count > 3 && left.count < 10 && left.contains("x1") && !left.contains("x20"))
    }

    @Test func theLastHourOrEverythingCanBeForgotten() throws {
        let h = Home(), chain = Chain(), r = Recall(home: h.url, keys: chain.keys)
        for ago in [10, hour - 10, hour + 10, 5 * hour] { add(r, ago, "\(Int(ago))", "Tomatoes by the wall") }
        #expect(r.forget(since: now - hour) && r.latest().map(\.title) == ["\(Int(hour + 10))", "\(Int(5 * hour))"])
        #expect(!r.isEmpty && r.clear() && r.isEmpty && r.count == 0 && !FileManager.default.fileExists(atPath: h.new.path))
        // And it can begin again.
        add(r, 0, "Garden", "Tomatoes by the wall")
        #expect(r.latest().count == 1)
    }

    /// Looking, pruning and forgetting make no file and ask for no key where there is nothing.
    @Test func nothingIsMadeUntilSomethingIsSaved() {
        let h = Home(), chain = Chain(), r = Recall(home: h.url, keys: chain.keys)
        r.tidy()
        #expect(r.isEmpty && r.count == 0 && r.search("x y").isEmpty && r.latest().isEmpty && r.forget(since: .distantPast) && r.clear() && r.trouble == nil)
        #expect(chain.asked == 0 && chain.kept.isEmpty && (try? FileManager.default.contentsOfDirectory(atPath: h.url.path)) == [])
    }

    /// What was being read when the person pressed pause, forget or delete isn't saved after it.
    @Test func nothingIsSavedAfterItWasForgotten() {
        let h = Home(), r = Recall(home: h.url)
        add(r, 0, "Garden", "Tomatoes by the wall")
        #expect(r.save(Seen(at: now, app: "Notes", title: "A", site: nil, text: "Beans by the gate"), began: 0))
        r.forget(since: .distantPast)
        #expect(!r.save(Seen(at: now, app: "Notes", title: "B", site: nil, text: "Beans by the gate"), began: 0) && r.isEmpty)
    }

    // MARK: the key

    @Test func theFilesShowNoWords() throws {
        let h = Home(), r = Recall(home: h.url)
        add(r, 0, "Garden", "Tomatoes by the wall")
        let raw = h.bytes()
        #expect(!raw.isEmpty && ["Tomatoes", "Garden", "Notes"].allSatisfy { !raw.contains($0) })
        let fm = FileManager.default, folder = h.new.deletingLastPathComponent()
        #expect(try fm.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int == 0o700)
        for f in RecallFile.all(h.new) where fm.fileExists(atPath: f) { #expect(try fm.attributesOfItem(atPath: f)[.posixPermissions] as? Int == 0o600, "\(f)") }
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        // Room that is given back really is.
        #expect(RecallFile(h.new)?.number("PRAGMA auto_vacuum") == 2)
    }

    @Test func aRowOnlyOpensWithItsKeyAndItsTime() throws {
        let e = Seen(at: now, app: "Notes", title: "Garden", site: "garden.example", text: "Tomatoes\nby the wall 🐭"), k = SymmetricKey(size: .bits256)
        let box = try #require(e.sealed(k))
        #expect(Seen(box, at: now, key: k) == e && Seen(box, at: now + 1, key: k) == nil && Seen(box, at: now, key: SymmetricKey(size: .bits256)) == nil && Seen(Data([1, 2]), at: now, key: k) == nil)
        #expect(e.sealed(k) != box)
    }

    @Test func itIsThereAgainAfterARestart() {
        let h = Home(), chain = Chain()
        add(Recall(home: h.url, keys: chain.keys), 0, "Garden", "Tomatoes by the wall")
        #expect(chain.kept.count == 1 && Recall(home: h.url, keys: chain.keys).search("tomatoes").count == 1)
    }

    /// macOS asks and the person says no, or the Keychain is locked: nothing is read, saved or deleted until they try again.
    @Test func aKeychainThatSaysNoLosesNothing() {
        let h = Home(), chain = Chain()
        add(Recall(home: h.url, keys: chain.keys), 0, "Garden", "Tomatoes by the wall")
        chain.refuses = true
        let r = Recall(home: h.url, keys: chain.keys)
        #expect(r.search("tomatoes").isEmpty && r.trouble == .refused && !r.isEmpty && r.count == 1)
        let asked = chain.asked
        add(r, 0, "Beans", "Beans by the gate"); r.tidy()
        #expect(r.count == 1 && chain.asked == asked && !h.bytes().contains("Beans"))      // and macOS doesn't ask every few seconds
        chain.refuses = false; r.tryAgain()
        #expect(r.trouble == nil && r.search("tomatoes").count == 1)
    }
    /// With no key to begin with, nothing is written in the open instead.
    @Test func withoutAKeychainNothingIsSaved() {
        let h = Home(), chain = Chain(); chain.refuses = true
        let r = Recall(home: h.url, keys: chain.keys)
        add(r, 0, "Garden", "Tomatoes by the wall")
        #expect(r.trouble == .refused && r.count == 0 && !h.bytes().contains("Tomatoes"))
    }

    @Test func aLostOrWrongKeyIsSaidAndDeletesNothing() {
        for wrong in [false, true] {
            let h = Home(), chain = Chain()
            add(Recall(home: h.url, keys: chain.keys), 0, "Garden", "Tomatoes by the wall")
            let name = chain.kept.keys.first!, key = chain.kept[name]!
            chain.kept[name] = wrong ? Data(repeating: 7, count: 32) : nil
            let r = Recall(home: h.url, keys: chain.keys)
            add(r, 0, "Beans", "Beans by the gate")
            #expect(r.trouble == .lost && r.count == 1 && r.search("tomatoes").isEmpty && !r.isEmpty)
            // The key comes back, as from a copy of the Keychain.
            chain.kept[name] = key; r.tryAgain()
            #expect(r.trouble == nil && r.search("tomatoes").count == 1)
            // The way out: all of it goes, and it begins anew with another key.
            chain.kept[name] = nil
            let s = Recall(home: h.url, keys: chain.keys)
            #expect(s.latest().isEmpty && s.trouble == .lost && s.clear() && s.trouble == nil)
            add(s, 0, "Beans", "Beans by the gate")
            #expect(s.latest().map(\.title) == ["Beans"] && chain.kept[name] == nil && chain.kept.count == 1)
        }
    }
    /// Its key is gone, but so is everything it locked: a new one costs nothing.
    @Test func aLostKeyToNothingIsReplaced() {
        let h = Home(), chain = Chain(), r = Recall(home: h.url, keys: chain.keys)
        add(r, 0, "Garden", "Tomatoes by the wall"); r.forget(since: .distantPast)
        chain.kept = [:]
        let s = Recall(home: h.url, keys: chain.keys)
        add(s, 0, "Beans", "Beans by the gate")
        #expect(s.trouble == nil && s.latest().map(\.title) == ["Beans"])
    }

    @Test func aFileThatCantBeReadStays() throws {
        let h = Home()
        try FileManager.default.createDirectory(at: h.new.deletingLastPathComponent(), withIntermediateDirectories: true)
        let junk = Data(repeating: 65, count: 5000)
        try junk.write(to: h.new)
        let r = Recall(home: h.url)
        add(r, 0, "Garden", "Tomatoes by the wall"); r.tidy()
        #expect(r.trouble == .broken && r.search("tomatoes").isEmpty && !r.isEmpty && !r.forget(since: .distantPast))
        #expect(try Data(contentsOf: h.new) == junk)
        #expect(r.clear() && r.isEmpty && r.trouble == nil)
        add(r, 0, "Garden", "Tomatoes by the wall")
        #expect(r.count == 1)
    }

    // MARK: what was there before

    @Test func whatWasSavedBeforeIsMovedOverWhole() {
        let h = Home(), rows = (0..<120).map { (ago: Double($0) * 700, title: "Old \($0)", text: "Tomatoes number \($0) by the wall") }
        h.writeOld(rows)
        let r = Recall(home: h.url)
        // It is found before it is moved, and it isn't moved by looking.
        #expect(r.count == 120 && !r.isEmpty && r.search("number 77").map(\.title) == ["Old 77"] && FileManager.default.fileExists(atPath: h.old.path))
        #expect(r.search("number 77").first.flatMap { r.full($0.id) } == "Tomatoes number 77 by the wall")
        #expect(r.moveOld() && RecallFile.all(h.old).allSatisfy { !FileManager.default.fileExists(atPath: $0) })
        #expect(r.count == 120 && r.search("tomatoes", limit: 500).map(\.title) == rows.map(\.title) && r.search("number 77").first.flatMap { r.full($0.id) } == "Tomatoes number 77 by the wall")
        #expect(!h.bytes().contains("Tomatoes"))
        #expect(r.moveOld() && r.count == 120)
    }
    /// The old file outlasted its move, as when the Mac went off in between.
    @Test func nothingIsMovedTwice() {
        let h = Home()
        h.writeOld([(10, "One", "Tomatoes by the wall"), (9000, "Two", "Beans by the gate")])
        let copy = RecallFile.all(h.old).compactMap { f in FileManager.default.contents(atPath: f).map { (f, $0) } }
        #expect(Recall(home: h.url).moveOld())
        for (f, d) in copy { FileManager.default.createFile(atPath: f, contents: d) }
        let r = Recall(home: h.url)
        #expect(r.moveOld() && r.count == 2 && !FileManager.default.fileExists(atPath: h.old.path))
    }
    @Test func withoutTheKeyTheOldOnesStayAndAreFound() {
        let h = Home(), chain = Chain(); chain.refuses = true
        h.writeOld([(10, "One", "Tomatoes by the wall"), (9000, "Two", "Beans by the gate")])
        let r = Recall(home: h.url, keys: chain.keys)
        #expect(!r.moveOld() && r.trouble == .refused && r.count == 2 && r.search("tomatoes").map(\.title) == ["One"])
        // They can still be forgotten.
        #expect(r.forget(since: now - 60) && r.latest().map(\.title) == ["Two"])
        chain.refuses = false; r.tryAgain()
        #expect(r.moveOld() && r.latest().map(\.title) == ["Two"] && r.count == 1)
        #expect(r.clear() && r.isEmpty)
    }
    @Test func deletingAllTakesTheOldFileToo() {
        let h = Home(); h.writeOld([(10, "One", "Tomatoes by the wall")])
        let r = Recall(home: h.url)
        #expect(r.clear() && r.isEmpty && !FileManager.default.fileExists(atPath: h.old.path))
        // One that isn't what it should be is left alone until the person deletes it.
        FileManager.default.createFile(atPath: h.old.path, contents: Data(repeating: 65, count: 4000))
        #expect(!r.moveOld() && !r.isEmpty && FileManager.default.fileExists(atPath: h.old.path) && r.clear() && r.isEmpty)
    }

    @Test func aWindowNobodyTouchesIsLeftAlone() {
        var p = RecallPace()
        func due(_ pid: pid_t, _ title: String, _ input: Double) -> Bool { p.due(pid, title, input: input) }
        #expect(due(1, "Clock", 10))
        // A page that is still coming is looked at twice more, and a clock that never stops not for ever.
        #expect(due(1, "Clock", 10.1) && due(1, "Clock", 9.9) && !due(1, "Clock", 10) && !due(1, "Clock", 10))
        // A key, another title or another window: again.
        #expect(due(1, "Clock", 11) && due(1, "Alarm", 11) && due(2, "Alarm", 11))
    }

    @Test func itSpendsAtMostAHundredthOfTheTime() {
        #expect(RecallPace.rest(0.01) == 8 && RecallPace.rest(0.3) == 30 && RecallPace.rest(5) == 120)
    }

    // MARK: what may be kept

    static func page(_ places: [String], site: String? = "garden.example") -> RecallRules {
        var f = RecallRules(); f.id = "com.google.Chrome"; f.app = "Google Chrome"; f.title = "Garden plan - Google Chrome"; f.browser = true; f.site = site; f.places = places; return f
    }
    static var notes: RecallRules { var f = RecallRules(); f.id = "com.apple.Notes"; f.app = "Notes"; f.title = "Garden plan"; return f }
    func with(_ f: RecallRules, _ change: (inout RecallRules) -> Void) -> String? { var f = f; change(&f); return f.why }

    @Test func ordinaryWindowsAreKept() {
        #expect(Self.notes.why == nil && Self.page(["https://garden.example/plan"]).why == nil && Self.page([]).why == nil)
        // Chrome's own list under the address bar and its tab search are there beside every page.
        #expect(Self.page(["chrome://omnibox-popup.top-chrome/", "https://garden.example/", "chrome://tab-search.top-chrome/"]).why == nil)
        // An advert that doesn't say where it is from, in a page that does.
        #expect(Self.page(["https://garden.example/", "", "about:blank"]).why == nil)
        #expect(Self.page([""]).why == nil && Self.page([""], site: nil).why == "unknown site")
    }
    @Test func whatIsNeverKept() {
        #expect(with(Self.notes) { $0.password = true } == "password field" && with(Self.page(["https://garden.example/login"])) { $0.password = true } == "password field")
        #expect(with(Self.notes) { $0.blocked = true } == "blocked" && with(Self.notes) { $0.shielded = true } == "shielded" && with(Self.notes) { $0.open = false } == "private window")
        for id in Policy.passwordApps { #expect(with(Self.notes) { $0.id = id } == "password app") }
        for app in ["Keeper Password Manager", "Strongbox", "KeePassXC", "Bitwarden", "Proton Pass", "Google Authenticator"] { #expect(with(Self.notes) { $0.app = app } == "password app", "\(app)") }
    }
    @Test func notAPageNobodyCanTellTheAddressOf() {
        #expect(Self.page([], site: nil).why == "unknown site")
        for url in ["about:blank", "file:///Users/x/plan.html", "data:text/html,x"] { #expect(Self.page([url]).why == "unknown site", "\(url)") }
    }
    @Test func notTheBrowsersOwnPagesOrAnExtensions() {
        for url in ["chrome://password-manager/passwords", "edge://settings/passwords", "chrome-extension://abcdef/popup.html", "moz-extension://1-2/vault.html", "devtools://devtools/x", "safari-web-extension://A/x.html"] {
            #expect(Self.page([url]).why == "browser's own page" && Self.page(["https://garden.example/", url]).why == "browser's own page", "\(url)")
        }
        // In an app that isn't a browser it is only how the app is made.
        #expect(with(Self.notes) { $0.places = ["app://index.html"] } == nil)
    }
    @Test func notSitesThePersonBlocked() {
        func why(_ f: RecallRules, _ url: String) -> String? { with(f) { $0.places.append(url); $0.isBlocked = { ("." + $0.lowercased()).hasSuffix(".bank.example") } } }
        for url in ["https://bank.example/account", "http://www.bank.example/", "HTTPS://Bank.Example/x"] {
            #expect(why(Self.page([]), url) == "blocked" && why(Self.page(["https://garden.example/"]), url) == "blocked" && why(Self.notes, url) == "blocked", "\(url)")
        }
        #expect(why(Self.page([]), "https://notbank.example/") == nil)
    }
}
