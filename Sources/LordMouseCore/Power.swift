import AppKit
import Carbon.HIToolbox

/// Locking the Mac, putting it to sleep, logging out of macOS, shutting down and restarting.
///
/// "Log out" by itself is about the account in the app or website in front, never about the Mac: only a request that names the
/// Mac or macOS comes here. Logging out, shutting down and restarting ask first, unless the person asks only before paying.
/// Nothing is forced: macOS lets every app ask about unsaved work, and an app may hold it up.
public enum Power {
    public enum Act: String, CaseIterable, Sendable { case lock, sleep, logOut = "log_out", shutDown = "shut_down", restart
        /// Ends the open apps, so it asks unless only paying is asked about.
        public var endsApps: Bool { self != .lock && self != .sleep }
    }

    /// How long the task goes on before it is done, with its Stop at hand: a "stop" said right after the yes still counts.
    nonisolated(unsafe) static var grace: Duration = .milliseconds(1500)
    /// After that the task ends and is written down first.
    private static let written: Duration = .milliseconds(300)

    private static let mac = #"(?:(?:the|my|this) )?(?:whole )?(?:mac|macbook|imac|macos|computer|laptop|pc)"#
    private static let asks: [(Act, String)] = [
        (.lock, "^lock (?:up )?(?:\(mac)|(?:(?:the|my|this) )?(?:mac |computer |laptop |pc )?screen)$"),
        (.sleep, "^(?:(?:put|send) \(mac) (?:to sleep|in(?:to)? sleep(?: mode)?)|sleep \(mac))$"),
        (.logOut, "^(?:log|sign) ?(?:me )?(?:out|off) (?:of |from )?\(mac)$|^log(?:out|off) (?:of |from )?\(mac)$"),
        (.shutDown, "^(?:shut ?down|power off|power down|turn off|switch off) \(mac)$|^(?:shut|power|turn|switch) \(mac) (?:down|off)$|^shut ?down$"),
        (.restart, "^(?:restart|reboot) \(mac)$|^reboot$")]

    /// The screen is locked, or somebody else is using the Mac: nothing can be pressed, and nobody sees a question.
    public static var screenLocked: Bool {
        guard let s = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return s["CGSSessionScreenIsLocked"] as? Bool == true || s[kCGSessionOnConsoleKey as String] as? Bool == false
    }

    /// What a plain request asks for. Nil for anything that doesn't name the Mac, except words that mean nothing else.
    public static func asked(_ step: String) -> Act? {
        let n = Language.norm(Language.clean(step))
        guard n.count < 60 else { return nil }
        return asks.first { n.range(of: $0.1, options: .regularExpression) != nil }?.0
    }

    /// Whether this one needs a yes. `plainly`: the person themselves asked for just this, in plain words.
    static func mustAsk(_ a: Act, plainly: Bool) -> Bool { !Policy.goesAhead && (a.endsApps || !plainly || Policy.mustAsk(nil)) }

    static func question(_ a: Act) -> Engine.Question {
        let what = switch a {
        case .lock: Said("Lock the Mac"); case .sleep: Said("Put the Mac to sleep"); case .logOut: Said("Log out of macOS")
        case .shutDown: Said("Shut down the Mac"); case .restart: Said("Restart the Mac")
        }
        return .init(what, app: "macOS", frame: .zero, detail: a.endsApps ? Said("This closes your open apps. Save your work first.").text : nil, risky: a.endsApps)
    }
    private static func doing(_ a: Act) -> Outcome {
        switch a {
        case .lock: .worked("Locking the Mac"); case .sleep: .worked("Putting the Mac to sleep"); case .logOut: .worked("Logging out of macOS")
        case .shutDown: .worked("Shutting down the Mac"); case .restart: .worked("Restarting the Mac")
        }
    }

    /// What really does it, in the app itself. Tests and copies built for testing never touch the Mac they run on.
    nonisolated(unsafe) static var really: (@Sendable (Act) -> Void)? = {
        #if DEBUG
        return nil
        #else
        return { tellMacOS($0) }
        #endif
    }()

    /// Does it, a moment from now. The yes was given already.
    static func act(_ a: Act) async -> Outcome {
        try? await Task.sleep(for: grace)
        // A pause in that time is waited out, and a stop counts.
        await Hold.shared.wait()
        if Task.isCancelled { return .stopped }
        if let really { Task.detached { try? await Task.sleep(for: written); really(a) } }
        return doing(a)
    }

    private static func tellMacOS(_ a: Act) {
        switch a {
        case .lock: Hands.lockKeys()
        case .sleep:
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["sleepnow"]
            try? p.run()
        case .logOut: tell("rlgo"); case .shutDown: tell("shut"); case .restart: tell("rest")
        }
    }
    /// The same request the Apple menu makes, without its own question. The first time, macOS asks whether LordMouse may.
    private static func tell(_ event: String) {
        let code = event.utf8.reduce(0) { $0 << 8 | OSType($1) }
        let e = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(code), targetDescriptor: .init(bundleIdentifier: "com.apple.loginwindow"),
                                       returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        do { _ = try e.sendEvent(options: [.waitForReply, .canInteract], timeout: 60) }
        catch { failed(error.localizedDescription) }
    }
    /// Told when macOS didn't do it.
    nonisolated(unsafe) public static var failed: @Sendable (String) -> Void = { _ in }
}
