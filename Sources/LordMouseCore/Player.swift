import AppKit

/// Music and Spotify tell whether they play or are paused, once the person lets LordMouse ask them. Nothing else on a Mac does: a video
/// that is paused in a browser stays unknown.
enum Player: String, CaseIterable, Sendable {
    case music = "com.apple.Music", spotify = "com.spotify.client"
    enum State: Sendable { case playing, paused, stopped }

    /// What each of them says, in a test. A copy built for testing never asks a real one.
    @TaskLocal static var pretend: [Player: State]?

    static func among(_ s: State) -> Player? { allCases.first { $0.state == s } }

    /// Nil: it isn't open, the person hasn't let LordMouse ask it, or it didn't answer in time. Never brings up a question of macOS.
    var state: State? {
        #if DEBUG
        return Self.pretend?[self]
        #else
        // It may take a second to answer, which the panel can't wait for.
        guard !Thread.isMainThread, isOpen, permission(ask: false) == noErr else { return nil }
        // The property "player state" of the app itself, by the codes both of them give it.
        guard let what = Self.playerState, let answer = try? event("core", "getd", about: what).sendEvent(options: [.waitForReply, .neverInteract], timeout: 1) else { return nil }
        switch answer.paramDescriptor(forKeyword: keyDirectObject)?.enumCodeValue {
        case Self.code("kPSP"): return .playing
        case Self.code("kPSp"): return .paused
        case Self.code("kPSS"): return .stopped
        default: return nil
        }
        #endif
    }

    /// Goes on with what is paused in it, without the media key, which may be about another app.
    func play() {
        #if !DEBUG
        _ = try? event(self == .music ? "hook" : "spfy", "Play").sendEvent(options: [.noReply, .neverInteract], timeout: 1)
        #endif
    }

    /// macOS asks the person once for each app whether LordMouse may talk to it. Only when they just asked for a song to go on, and only if
    /// it isn't known yet. Not on the main thread, and for no longer than somebody takes to read it.
    static func askToKnow() async {
        #if !DEBUG
        guard Run.current.atTheMac, !Run.current.guide else { return }
        for p in allCases where p.isOpen && p.permission(ask: false) == OSStatus(errAEEventWouldRequireUserConsent) {
            let answered = Task.detached { p.permission(ask: true) }
            await withTaskGroup(of: Void.self) { g in
                g.addTask { _ = await answered.value }
                g.addTask { try? await Task.sleep(for: .seconds(30)) }
                await g.next(); g.cancelAll()
            }
        }
        #endif
    }

    // MARK: Apple events

    static func code(_ s: String) -> OSType { s.utf8.reduce(0) { $0 << 8 | OSType($1) } }
    static var playerState: NSAppleEventDescriptor? {
        let r = NSAppleEventDescriptor.record()
        r.setDescriptor(.init(typeCode: code("prop")), forKeyword: code("want"))
        r.setDescriptor(.init(enumCode: code("prop")), forKeyword: code("form"))
        r.setDescriptor(.init(typeCode: code("pPlS")), forKeyword: code("seld"))
        r.setDescriptor(.null(), forKeyword: code("from"))
        return r.coerce(toDescriptorType: code("obj "))
    }
    #if !DEBUG
    private var isOpen: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
    private func event(_ kind: String, _ id: String, about: NSAppleEventDescriptor? = nil) -> NSAppleEventDescriptor {
        let e = NSAppleEventDescriptor(eventClass: Self.code(kind), eventID: Self.code(id), targetDescriptor: .init(bundleIdentifier: rawValue),
                                       returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let about { e.setParam(about, forKeyword: keyDirectObject) }
        return e
    }
    private func permission(ask: Bool) -> OSStatus {
        let to = NSAppleEventDescriptor(bundleIdentifier: rawValue)
        guard let d = to.aeDesc else { return OSStatus(procNotFound) }
        return withExtendedLifetime(to) { AEDeterminePermissionToAutomateTarget(d, typeWildCard, typeWildCard, ask) }
    }
    #endif
}
