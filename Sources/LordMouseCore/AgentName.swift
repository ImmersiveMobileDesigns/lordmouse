import Foundation

/// The name an AI agent gives itself. It is only a label: it decides nothing, and it can't be one of LordMouse's own.
public enum AgentName {
    /// How LordMouse writes down where a request came from when it wasn't an agent.
    static let own = ["typed", "spoken", "link", "Siri", "workflow", "scheduled", "LordMouse", "This Mac"]

    /// The name to show and to keep, or nil when it has none that can be used: empty, or one of LordMouse's own or a phone's.
    public static func clean(_ raw: String?, phones: [String] = Relay.phones.map(\.name)) -> String? {
        // On one line, with nothing invisible in it, and short enough to leave the rest of the question on screen.
        let seen = (raw ?? "").unicodeScalars.map { s -> Character in
            switch s.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator, .spaceSeparator: " "
            default: Character(s)
            }
        }
        // Some letters are drawn as nothing. And a pile of accents counts as one character, but can cover the lines around it.
        var marks = 0
        let shown = String(String.UnicodeScalarView(String(seen).unicodeScalars.filter { s in
            let p = s.properties
            if [.format, .privateUse, .unassigned, .surrogate].contains(p.generalCategory) || p.isDefaultIgnorableCodePoint { return false }
            marks = [.nonspacingMark, .enclosingMark, .spacingMark].contains(p.generalCategory) ? marks + 1 : 0
            return marks <= 3
        }))
        let name = String(shown.split(separator: " ").joined(separator: " ").prefix(40)).trimmingCharacters(in: .whitespaces)
        let k = key(name)
        return k.isEmpty || (own + phones).contains { key($0) == k } ? nil : name
    }
    /// "Typed", "ＴＹＰＥＤ" and "“typed”" are all the same name.
    private static func key(_ s: String) -> String {
        String(s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).unicodeScalars.filter(CharacterSet.alphanumerics.contains).map(Character.init))
    }
}

extension Sequence where Element == History.Entry {
    /// What an AI agent may read back: only what it asked for itself, by `Visitor.id` and never by name. The person's own requests
    /// never count, and neither do entries from before LordMouse kept track of which agent asked.
    public func asked(byAgent id: String) -> [History.Entry] { filter { $0.agent == true && $0.agentID == id } }

    /// What the person asked for themselves: typed, said, a workflow they picked, through Siri or from a phone that is still paired. Not what a link asked, and not
    /// what an agent asked before LordMouse kept track of that.
    public func askedByPerson(phones: [String] = Relay.phones.map(\.name)) -> [History.Entry] {
        let theirs = Set(["typed", "spoken", "workflow", "Siri"] + phones)
        return filter { $0.agent != true && theirs.contains($0.via) }
    }
}
