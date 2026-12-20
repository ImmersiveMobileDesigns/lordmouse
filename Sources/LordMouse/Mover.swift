import AppKit
import LordMouseCore
import Security
import SwiftUI

/// Puts LordMouse in the Applications folder and reopens it from there. Nothing moves until the person clicks.
/// What to do is decided in LordMouseCore/Move.swift. This looks at the disk, copies, checks and swaps.
/// The mark macOS puts on downloads only comes off LordMouse's own new copy, after that click, and only if Apple notarized it and
/// its signature is whole. Nothing is ever deleted: what's replaced goes to the Trash.
@MainActor final class Mover: ObservableObject {
    static let shared = Mover()

    enum State: Equatable {
        case ready, moving, opening
        /// Something went wrong, so the person is asked to drag it themselves.
        case failed
        /// The older one in Applications didn't close when asked.
        case stillOpen
    }
    @Published fileprivate(set) var plan: Move.Plan
    @Published fileprivate(set) var state = State.ready

    /// The app to move, and the folder it belongs in. Tests use folders of their own.
    let app: URL, folder: URL
    private(set) var here: Move.Here
    /// Whether Apple notarized this app. nil: not checked yet, because that can take a second. It's assumed until then, and checked again on the copy.
    private var notarized: Bool?
    var target: URL { folder.appendingPathComponent("LordMouse.app") }
    /// Asks before replacing an older one.
    var agrees: (Move.Copy, Move.Here) -> Bool = Mover.ask
    /// Extra words for `open`, and what ends this copy. Only tests change them.
    var openWith: [String] = [], quit: () -> Void = { NSApp.terminate(nil) }

    init(app: URL = Bundle.main.bundleURL, folder: URL = URL(fileURLWithPath: "/Applications")) {
        self.app = app; self.folder = folder
        (here, plan) = Self.look(app, folder, notarized: true)
    }

    // MARK: what the person clicks

    func go() async {
        guard state != .moving, state != .opening, case .go(_, let over) = plan else { return }
        if let over {
            guard agrees(over, here) else { return }
            state = .moving
            guard await close(over) else { state = .stillOpen; return }
        }
        state = .moving
        let app = app, target = target, folder = folder
        // Look again: answering can take a while, and the one there may have updated itself.
        let known = notarized ?? true
        let (h, now) = await Task.detached { Self.look(app, folder, notarized: known) }.value
        guard case .go(let trash, let old) = now, old?.version == over?.version, old?.build == over?.build else { here = h; plan = now; state = .ready; return }
        if old?.running == true { state = .stillOpen; return }
        do {
            try await Task.detached { try Self.put(app, at: target, replacing: old != nil) }.value
            // The new one is in place, so this isn't needed any more. A random path is only a view of it.
            if trash, let real = h.path { try? FileManager.default.trashItem(at: URL(fileURLWithPath: real), resultingItemURL: nil) }
            open(target)
        } catch Failure.randomised { notarized = false; plan = .drag(.randomised, quit: false); state = .ready }
        catch { state = .failed }
    }

    /// Opens the one in Applications once this one has quit: two at once would fight over the shortcut.
    func open(_ there: URL) {
        guard state != .opening else { return }
        guard Self.isOurs(there) else { state = .failed; return }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", #"n=0; while kill -0 "$0" 2>/dev/null && [ $n -lt 100 ]; do sleep 0.1; n=$((n+1)); done; exec /usr/bin/open "$@""#, "\(ProcessInfo.processInfo.processIdentifier)"] + openWith + [there.path]
        do { try p.run() } catch { state = .failed; return }
        state = .opening
        // Closing the Setup window usually means "later", and quitting closes it too. This time Setup goes on in the other copy.
        let step = Model.setupOpenAt, ai = Preferences.provider, unchecked = NewMac.aiIsUnchecked
        for w in NSApp.windows where w.styleMask.contains(.closable) { w.close() }
        Model.putOffSetup = false; Model.setupOpenAt = step
        if unchecked { Preferences.provider = ai; NewMac.aiIsUnchecked = true }
        quit()
    }

    /// Shows what to drag. A disk image has the Applications folder right beside it, and a Finder window has it in the sidebar.
    func showMe() {
        guard let path = here.path else { NSWorkspace.shared.open(folder); return }
        let real = URL(fileURLWithPath: path)
        if here.readOnly, let image = (try? real.resourceValues(forKeys: [.volumeURLKey]))?.volume { NSWorkspace.shared.open(image) }
        else { NSWorkspace.shared.activateFileViewerSelecting([real]) }
    }

    /// Runs while the line is on screen, so a drag in Finder is noticed and LordMouse goes on from Applications.
    func lookAgain() async {
        guard state != .moving, state != .opening else { return }
        let app = app, folder = folder, known = notarized
        let (sure, h, now) = await Task.detached(priority: .utility) {
            let sure = known ?? (!Self.place(app).randomised || Self.isNotarized(app))      // only matters for a random path
            let (h, now) = Self.look(app, folder, notarized: sure)
            return (sure, h, now)
        }.value
        notarized = sure
        guard state != .moving, state != .opening else { return }
        if let there = Move.landed(before: plan, now: now) { open(URL(fileURLWithPath: there.path)); return }
        // While Finder is still copying, what's there isn't whole yet.
        if case .drag(.somethingElse, _) = now, case .drag = plan { return }
        guard now != plan else { return }
        here = h; plan = now; state = .ready
    }

    // MARK: looking

    nonisolated static func look(_ app: URL, _ folder: URL, notarized: Bool) -> (Move.Here, Move.Plan) {
        let place = place(app), info = info(app), target = folder.appendingPathComponent("LordMouse.app")
        let here = Move.Here(path: place.path, version: info.version, build: info.build, randomised: place.randomised, notarized: notarized, readOnly: place.readOnly,
                             mayWrite: FileManager.default.isWritableFile(atPath: folder.path))
        var there: Move.Copy?
        if (try? FileManager.default.attributesOfItem(atPath: target.path)) != nil {
            let i = Self.info(target), ours = isOurs(target)
            there = .init(path: target.path, version: i.version, build: i.build, ours: ours, running: !running(target).isEmpty, runsInPlace: Move.runsInPlace(mark: mark(target)))
        }
        return (here, Move.plan(here, there: there, folders: [folder.path, NSHomeDirectory() + "/Applications"]))
    }

    /// Read from the file itself, because Bundle remembers what was there before.
    nonisolated private static func info(_ app: URL) -> (id: String, version: String, build: String) {
        let d = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        return (d?["CFBundleIdentifier"] as? String ?? "", d?["CFBundleShortVersionString"] as? String ?? "0", d?["CFBundleVersion"] as? String ?? "0")
    }

    /// Where an app really is. A random path is a read-only view of the real one, and macOS says which.
    nonisolated static func place(_ app: URL) -> (path: String?, randomised: Bool, readOnly: Bool) {
        guard let v = volume(app.path) else { return (app.path, false, false) }
        guard v.type == "nullfs" || app.path.contains("/AppTranslocation/") else { return (app.path, false, v.readOnly) }
        guard v.from.hasSuffix(".app"), let real = volume(v.from) else { return (nil, true, true) }
        return (v.from, true, real.readOnly)
    }
    nonisolated private static func volume(_ path: String) -> (from: String, type: String, readOnly: Bool)? {
        var s = statfs()
        guard statfs(path, &s) == 0 else { return nil }
        func text<T>(_ t: T) -> String { withUnsafeBytes(of: t) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }
        return (text(s.f_mntfromname), text(s.f_fstypename), s.f_flags & UInt32(MNT_RDONLY) != 0)
    }

    nonisolated fileprivate static func mark(_ app: URL) -> String? {
        var b = [UInt8](repeating: 0, count: 1024)
        let n = getxattr(app.path, "com.apple.quarantine", &b, b.count, 0, 0)
        return n >= 0 ? String(decoding: b[0..<n], as: UTF8.self) : errno == ENOATTR ? nil : ""
    }

    /// Whole, and signed as the same app by the same developer as this one: the rule is the one in this copy's own signature.
    nonisolated static func isOurs(_ app: URL) -> Bool {
        var me: SecCode?, mine: SecStaticCode?, rule: SecRequirement?, code: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &mine) == errSecSuccess, let mine,
              SecCodeCopyDesignatedRequirement(mine, [], &rule) == errSecSuccess, let rule,
              SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode), rule) == errSecSuccess
    }

    /// Apple checked this very app and its signature is whole. Without internet, the proof that comes with a release is enough.
    nonisolated static func isNotarized(_ app: URL) -> Bool {
        #if DEBUG
        if pretendNotarized { return true }
        #endif
        var code: SecStaticCode?, rule: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("notarized" as CFString, [], &rule) == errSecSuccess, let rule else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode), rule) == errSecSuccess
    }
    #if DEBUG
    nonisolated(unsafe) static var pretendNotarized = false      // a throwaway app in a test never is
    #endif

    nonisolated private static func running(_ app: URL) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: info(app).id).filter {
            $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && $0.bundleURL.flatMap { place($0).path } == app.path
        }
    }

    // MARK: moving

    enum Failure: Error { case notOurs, randomised, disk(Int32) }

    /// Copies beside the target, checks the copy, then puts it in place in one step. The one that was there goes to the Trash after that.
    /// If anything fails, the folder is as it was.
    nonisolated static func put(_ app: URL, at target: URL, replacing: Bool) throws {
        let fm = FileManager.default
        let work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target.deletingLastPathComponent(), create: true)
        let copy = work.appendingPathComponent(target.lastPathComponent)
        var holdsOld = false
        defer { if !holdsOld { try? fm.removeItem(at: work) } }      // only ever our own copy
        try fm.copyItem(at: app, to: copy)
        guard isOurs(copy) else { throw Failure.notOurs }
        if !Move.runsInPlace(mark: mark(copy)) {
            guard isNotarized(copy) else { throw Failure.randomised }
            try unmark(copy)
            guard isOurs(copy), Move.runsInPlace(mark: mark(copy)) else { throw Failure.randomised }
        }
        // Without `replacing`, this fails if something appeared there in the meantime.
        func swap() -> Bool { renamex_np(copy.path, target.path, UInt32(replacing ? RENAME_SWAP : RENAME_EXCL)) == 0 }
        guard swap() else { throw Failure.disk(errno) }
        guard replacing else { return }
        holdsOld = true
        do { try fm.trashItem(at: copy, resultingItemURL: nil); holdsOld = false }
        catch { holdsOld = !swap(); throw error }
    }

    /// Takes the mark for downloads off everything in LordMouse's own new copy. The one the person downloaded keeps it.
    nonisolated private static func unmark(_ copy: URL) throws {
        let inside = FileManager.default.enumerator(at: copy, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        for f in [copy] + inside where removexattr(f.path, "com.apple.quarantine", XATTR_NOFOLLOW) != 0 && errno != ENOATTR { throw Failure.disk(errno) }
    }

    /// Asks the older one to quit, the normal way, so it can finish what it's doing.
    private func close(_ old: Move.Copy) async -> Bool {
        let url = URL(fileURLWithPath: old.path)
        for a in Self.running(url) { a.terminate() }
        for _ in 0..<50 { if Self.running(url).isEmpty { return true }; try? await Task.sleep(for: .milliseconds(100)) }
        return false
    }

    static func ask(_ old: Move.Copy, _ here: Move.Here) -> Bool {
        let n = Move.names(old, here), a = NSAlert()
        a.messageText = String(localized: "Replace the older LordMouse in Applications?")
        a.informativeText = old.running ? String(localized: "Version \(n.there) is there and open. It will quit and go to the Trash. This one is version \(n.here).")
                                        : String(localized: "Version \(n.there) is there. It will go to the Trash. This one is version \(n.here).")
        a.addButton(withTitle: String(localized: "Replace")); a.addButton(withTitle: String(localized: "Cancel"))
        NSApp.activate()
        return a.runModal() == .alertFirstButtonReturn
    }
}

/// The line in Setup while LordMouse isn't in the Applications folder. macOS ties permissions to where the app is, so this comes first.
struct MoveLine: View {
    @ObservedObject var mover: Mover

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill").font(.title3).foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(words)
                if let more { Text(more).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if mover.state == .moving || mover.state == .opening { ProgressView().controlSize(.small) } else { button.fixedSize() }
        }
        .padding(12).background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); if !Model.quiet, !Task.isCancelled { await mover.lookAgain() } } }
    }

    private static let dragFirst: LocalizedStringKey = "Drag LordMouse into your Applications folder first, then open it from there. Otherwise macOS can forget it."

    private var words: LocalizedStringKey {
        switch (mover.state, mover.plan) {
        case (.moving, _): "Moving LordMouse to Applications…"
        case (.opening, _): "Opening LordMouse from Applications…"
        case (.stillOpen, _): "The LordMouse in Applications is still open. Quit it, then try again."
        case (.failed, _), (_, .drag(.somethingElse, _)), (_, .stay): Self.dragFirst
        case (_, .go): "Move LordMouse to your Applications folder first. Otherwise macOS can forget it."
        case (_, .open(_, newer: true)): "A newer LordMouse is already in your Applications folder."
        case (_, .open): "LordMouse is already in your Applications folder."
        case (_, .drag(.again, _)): "macOS runs this LordMouse from a temporary place. Drag it out of Applications, then back in."
        case (_, .drag): "Drag LordMouse onto Applications, so macOS remembers it. Then it reopens by itself."
        }
    }
    private var more: LocalizedStringKey? {
        guard mover.state != .moving, mover.state != .opening, case .drag(let why, let quit) = mover.plan else { return nil }
        return quit ? "The LordMouse in Applications is open. Quit it first." : why == .notAllowed ? "macOS will ask for an administrator’s password." : nil
    }
    @ViewBuilder private var button: some View {
        switch (mover.state, mover.plan) {
        case (.failed, _), (_, .drag), (_, .stay): Button("Show Me") { mover.showMe() }
        case (_, .go): Button("Move to Applications") { Task { await mover.go() } }
        case (_, .open(let there, _)): Button("Open That One") { mover.open(URL(fileURLWithPath: there.path)) }
        }
    }
}

#if DEBUG
/// LORDMOUSE_MOVETEST=dir, in a throwaway app with its own bundle ID: LORDMOUSE_MOVEDO says what to do, LORDMOUSE_MOVETO is the folder
/// it moves to instead of Applications, and LORDMOUSE_MOVEFROM moves another app than the one that runs. Writes what happened to dir/log.txt. The copy it reopens gets "arrived" and only says where it is.
@MainActor func moveTest(_ m: Model, _ dir: String) async {
    let env = ProcessInfo.processInfo.environment, job = env["LORDMOUSE_MOVEDO"] ?? ""
    Model.quiet = true
    func say(_ s: String) {
        let line = Data((s + "\n").utf8), path = dir + "/log.txt"
        if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: URL(fileURLWithPath: path)) }
    }
    if job == "wait" { say("older one running"); try? await Task.sleep(for: .seconds(40)); exit(0) }
    if job == "arrived" {
        say("arrived at \(Bundle.main.bundlePath), version \(Model.version), setup opens: \(SetupStep.opensItself(done: Model.didSetup, putOff: Model.putOffSetup, canControl: false)), marked: \(Mover.mark(Bundle.main.bundleURL) ?? "no")"); exit(0)
    }
    if job == "pictures" { movePictures(m, dir); exit(0) }
    guard let to = env["LORDMOUSE_MOVETO"], !to.hasPrefix("/Applications"), Bundle.main.bundleIdentifier != Update.bundleID else { say("needs a folder and a bundle ID of its own"); exit(1) }
    let from = env["LORDMOUSE_MOVEFROM"].map { URL(fileURLWithPath: $0) } ?? Bundle.main.bundleURL
    Mover.pretendNotarized = job == "notarized"
    let began = Date(), v = Mover(app: from, folder: URL(fileURLWithPath: to))
    say("looked in \(Int(Date().timeIntervalSince(began) * 1000)) ms, plan: \(v.plan)")
    v.agrees = { old, here in say("asked: \(Move.names(old, here)), open: \(old.running)"); return job != "decline" }
    v.openWith = ["-g", "--env", "LORDMOUSE_MOVETEST=\(dir)", "--env", "LORDMOUSE_MOVEDO=arrived", "--env", "LORDMOUSE_TESTDATA=\(env["LORDMOUSE_TESTDATA"] ?? dir)"]
    if job == "put" {      // moves a marked app without opening it, because macOS would ask about that on screen
        do { try Mover.put(from, at: v.target, replacing: false); say("put there, still marked: \(Mover.mark(v.target) ?? "no")") } catch { say("not put there: \(error)") }
        exit(0)
    }
    m.showSetup()      // open, as it is for a person, but unseen
    if job == "drag" {
        say("waiting")
        for _ in 0..<100 { try? await Task.sleep(for: .milliseconds(200)); await v.lookAgain(); if v.state != .ready { break } }
    } else if case .open(let there, _) = v.plan { v.open(URL(fileURLWithPath: there.path)) } else { await v.go() }
    say("now: \(v.state), plan: \(v.plan)")
    try? await Task.sleep(for: .seconds(2)); exit(0)      // only when it didn't quit by itself
}

/// Every state of the line, in the first step, and one in the second.
@MainActor private func movePictures(_ m: Model, _ dir: String) {
    if let icon = NSImage(contentsOfFile: "Resources/LordMouse.png") { NSApp.applicationIconImage = icon }
    let s = SetupModel(), v = Mover.shared, there = Move.Copy(path: "/Applications/LordMouse.app", version: "0.2.0", build: "9", ours: true)
    func draw(_ name: String, _ plan: Move.Plan, _ state: Mover.State = .ready) {
        v.plan = plan; v.state = state
        for (look, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            let h = NSHostingView(rootView: SetupView(m: m, s: s).background(Color(nsColor: .windowBackgroundColor))); h.frame = NSRect(origin: .zero, size: h.fittingSize)
            let w = NSWindow(contentRect: h.frame, styleMask: [.borderless], backing: .buffered, defer: false); w.appearance = NSAppearance(named: look); w.contentView = h
            h.layoutSubtreeIfNeeded(); picture(h, "\(dir)/move-\(name)-\(suffix).png")
        }
    }
    let go = Move.Plan.go(trash: true, over: nil)
    draw("go", go); draw("moving", go, .moving); draw("opening", go, .opening); draw("failed", go, .failed); draw("still-open", go, .stillOpen)
    draw("there", .open(there, newer: false)); draw("newer", .open(there, newer: true))
    draw("drag", .drag(.randomised, quit: false)); draw("drag-quit", .drag(.randomised, quit: true)); draw("drag-password", .drag(.notAllowed, quit: false))
    draw("drag-again", .drag(.again, quit: false)); draw("drag-other", .drag(.somethingElse, quit: false))
    m.canControl = false; s.step = .permissions; draw("go-permissions", go); draw("drag-permissions", .drag(.randomised, quit: false))
}
#endif
