import Foundation

/// How LordMouse gets into the Applications folder. Only the decisions are here: Mover.swift looks at the disk and does the work.
///
/// macOS runs a downloaded app from a random, read-only path until a person has moved it themselves in Finder. The mark on the
/// download says whether that happened, and every copy keeps it. So a copy of an app nobody moved yet would still run from a random
/// path, even in Applications. When the person clicks Move to Applications, LordMouse takes the mark off its own new copy, but only
/// if Apple notarized it and its signature is whole. Otherwise the mark stays and the person is asked for one drag instead.
public enum Move {
    /// A LordMouse found in the Applications folder.
    public struct Copy: Equatable, Sendable {
        public var path: String, version: String, build: String
        /// Whole, and signed as LordMouse by the same developer as the one that's running.
        public var ours: Bool
        public var running: Bool
        /// macOS runs it from where it is, not from a random path.
        public var runsInPlace: Bool
        public init(path: String, version: String, build: String, ours: Bool, running: Bool = false, runsInPlace: Bool = true) {
            self.path = path; self.version = version; self.build = build; self.ours = ours; self.running = running; self.runsInPlace = runsInPlace
        }
    }

    /// The LordMouse that's running, and what it may do.
    public struct Here: Equatable, Sendable {
        /// Where it really is. nil: macOS runs it from a random path and doesn't say where it came from.
        public var path: String?
        public var version: String, build: String
        public var randomised: Bool
        /// Apple checked this very app, so the mark may come off a copy of it.
        public var notarized: Bool
        /// On a disk image, where it can only be copied from.
        public var readOnly: Bool
        /// Whether this person may put apps in the Applications folder without an administrator's password.
        public var mayWrite: Bool
        public init(path: String?, version: String, build: String, randomised: Bool = false, notarized: Bool = false, readOnly: Bool = false, mayWrite: Bool = true) {
            self.path = path; self.version = version; self.build = build; self.randomised = randomised; self.notarized = notarized; self.readOnly = readOnly; self.mayWrite = mayWrite
        }
    }

    public enum Plan: Equatable, Sendable {
        /// It's where it should be.
        case stay
        /// One click does it. `trash`: the one that's running goes to the Trash afterwards. `over`: an older one to replace, once the person agrees.
        case go(trash: Bool, over: Copy?)
        /// The same or a newer one is there already, so that's the one to open.
        case open(Copy, newer: Bool)
        /// Only the person can do it, in Finder. `quit`: an older one is open there, and Finder can't replace it until it's closed.
        case drag(Why, quit: Bool)
    }
    public enum Why: Equatable, Sendable {
        /// macOS would run LordMouse's own copy from a random path, and Apple didn't notarize it, so the mark stays.
        case randomised
        /// The same, but it's in Applications already: it has to be dragged out and back in.
        case again
        /// Finder can ask for an administrator's password, LordMouse can't.
        case notAllowed
        /// Something else has that name, or it's damaged. LordMouse doesn't touch it, and Finder asks before replacing it.
        case somethingElse
    }

    /// `there`: what has LordMouse's name in the Applications folder. `folders`: where apps belong, for everyone or for this person.
    public static func plan(_ here: Here, there: Copy?, folders: [String]) -> Plan {
        if let p = here.path, folders.contains(where: { p.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }) {
            guard here.randomised else { return .stay }
            // Dragged out and back in since: that one runs in place.
            if let there, there.ours, there.runsInPlace, !older(there, than: here) { return .open(there, newer: false) }
            return .drag(.again, quit: false)
        }
        if let there {
            guard there.ours else { return .drag(.somethingElse, quit: there.running) }
            if !older(there, than: here) { return .open(there, newer: older(here, than: there)) }
        }
        let open = there?.running == true
        if here.randomised, !here.notarized { return .drag(.randomised, quit: open) }
        if !here.mayWrite { return .drag(.notAllowed, quit: open) }
        return .go(trash: !here.readOnly && here.path != nil, over: there)
    }

    /// Whether a person's drag has just put LordMouse in Applications, so it can go on from there by itself.
    public static func landed(before: Plan, now: Plan) -> Copy? {
        if case .drag = before, case .open(let there, _) = now, there.runsInPlace { there } else { nil }
    }

    static func older(_ a: Copy, than b: Here) -> Bool { older((a.version, a.build), (b.version, b.build)) }
    static func older(_ a: Here, than b: Copy) -> Bool { older((a.version, a.build), (b.version, b.build)) }
    private static func older(_ a: (String, String), _ b: (String, String)) -> Bool {
        if Update.newer(b.0, than: a.0) { return true }
        return !Update.newer(a.0, than: b.0) && Update.newer(b.1, than: a.1)
    }

    /// Both versions as people should read them. The build number only shows when nothing else tells them apart.
    public static func names(_ there: Copy, _ here: Here) -> (there: String, here: String) {
        there.version == here.version ? ("\(there.version) (\(there.build))", "\(here.version) (\(here.build))") : (there.version, here.version)
    }

    /// What the mark macOS puts on downloads says, like "0083;6b2ac4b1;Safari;…". Without one, or once a person moved the app
    /// in Finder, macOS runs it from where it is. An odd one counts as not moved: then the person is asked to drag it.
    public static func runsInPlace(mark: String?) -> Bool {
        guard let mark else { return true }
        guard let flags = UInt32(mark.prefix { $0 != ";" }, radix: 16) else { return false }
        return flags & 0x0080 == 0 || flags & 0x0100 != 0
    }
}
