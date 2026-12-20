import CryptoKit
import Foundation

/// Each AI app gets a key when the person clicks Connect, so LordMouse knows next time that it's the same app. The key is only in that
/// app's own setup: LordMouse keeps a fingerprint of it, which can't be turned back into the key.
/// It tells apps apart that say who they are. It doesn't keep out a program that reads the other apps' files.
public enum AgentKeys {
    /// The key's name in an app's setup.
    public static let variable = "LORDMOUSE_AGENT_KEY"

    static func fresh() -> String { Relay.b64(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }) }
    static func fingerprint(_ key: String) -> String { SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined() }

    /// From now on this key is that app's, and its last one no longer counts.
    static func keep(_ key: String, for c: Connect.Client) { UserDefaults.standard.set(fingerprint(key), forKey: place(c)) }
    static func forget(_ c: Connect.Client) { UserDefaults.standard.removeObject(forKey: place(c)) }
    /// The app this key was made for, or nil when LordMouse didn't make it or it no longer counts.
    static func app(with key: String?) -> Connect.Client? {
        guard let key, !key.isEmpty else { return nil }
        let f = fingerprint(key)
        return Connect.Client.allCases.first { UserDefaults.standard.string(forKey: place($0)) == f }
    }
    /// One place each: two apps can be connected at the same moment.
    private static func place(_ c: Connect.Client) -> String { "agent.key." + c.rawValue }

    #if DEBUG
    /// For the app's own checks: a key for this app while `body` runs, and what was there before put back.
    @MainActor public static func pretend<T>(_ c: Connect.Client, _ body: (String) async -> T) async -> T {
        let was = UserDefaults.standard.string(forKey: place(c)), key = fresh()
        keep(key, for: c); defer { UserDefaults.standard.set(was, forKey: place(c)) }
        return await body(key)
    }
    #endif
}

/// The AI agents on the line, and which of them the person let in.
public struct Visitors: Sendable {
    public struct Visitor: Equatable, Sendable {
        /// Whose requests it may read back: the app's, or this connection's alone.
        public let id: String
        /// What it's called on screen. Nil when it has no name that can be shown.
        public let name: String?
        /// It has the key LordMouse made for that app. Without one, the name is only what it says.
        public let known: Bool

        public var shown: String { name ?? String(localized: "An AI agent") }
        /// The `lordmouse` command, which Raycast uses too.
        public var isTerminal: Bool { !known && name == "Terminal" }
        /// What the person should know before a yes, when LordMouse can't tell who this is.
        var doubt: String? {
            if known { return nil }
            return name.map { String(localized: "It calls itself \($0). LordMouse can’t check that.") } ?? String(localized: "LordMouse can’t tell which app this is.")
        }
    }
    private var strangers: [Int: String] = [:]
    private var inside: [Int: Visitor] = [:]
    private var refusedAt: Date?

    public init() {}

    /// The person said no. For two minutes no agent brings the question up again: connecting anew, or under another name, is no way around that.
    public mutating func refused(now: Date = Date()) { refusedAt = now }
    public func rests(now: Date = Date()) -> Bool { refusedAt.map { (0..<120).contains(now.timeIntervalSince($0)) } ?? false }

    /// Who asks on this connection. Looked up again for every request: a key can be taken away in between.
    public mutating func who(_ connection: Int, calls name: String?, key: String?) -> Visitor {
        if let app = AgentKeys.app(with: key) { return Visitor(id: app.rawValue, name: app.title, known: true) }
        if let v = inside[connection], !v.known { return v }          // keeps the name the person said yes to
        // Made for this connection and never used again, so nobody can come back for these requests later.
        let id = strangers[connection] ?? UUID().uuidString
        strangers[connection] = id
        return Visitor(id: id, name: AgentName.clean(name), known: false)
    }
    public func isIn(_ connection: Int, _ v: Visitor) -> Bool { inside[connection] == v }
    /// The person said yes.
    public mutating func letIn(_ connection: Int, _ v: Visitor) { inside[connection] = v }
    /// Whether it may stop this request: its own, asked on this connection or, with its app's key, on another. Never another agent's.
    /// The `lordmouse` command is a new connection each time, and a person typed it, so that stops whatever an agent asked.
    public func mayStop(_ run: Run?, _ v: Visitor, on connection: Int) -> Bool {
        guard let run, let agent = run.agent else { return false }        // the person's own request is never an agent's to stop
        return agent == connection || (v.known && run.agentID == v.id) || v.isTerminal
    }
    public mutating func left(_ connection: Int) { inside[connection] = nil; strangers[connection] = nil }
}
