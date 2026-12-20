import Foundation

/// LordMouse's own Settings: they are the person's to change. A request, an AI too, can only bring them up.
extension Finder_ {
    /// Shows a page of them. The app puts this here; without it nothing opens.
    @MainActor public static var showOwn: ((_ tab: Int) -> Void)?

    /// A page of Settings, by its number there: its name, and what is on it, for telling the person.
    static func ownPage(_ tab: Int) -> (name: String, has: String) {
        switch tab {
        case 1: ("AI", "It has which AI is used, its model, whether it may see the screen, and limits on spending.")
        case 2: ("Control", "It has when LordMouse asks first, how it scrolls, and what it does when the user touches the mouse.")
        case 3: ("Apps & Sites", "It has the apps and websites LordMouse may work in.")
        case 4: ("Memory", "It has what LordMouse remembers for the user, the history of requests, and screen memory.")
        case 5: ("Workflows", "It has saved requests that run by name, or by themselves at a time the user sets.")
        case 6: ("Connections", "It has the user's phone, other AI agents, Terminal and links.")
        case 7: ("Privacy", "It has whether LordMouse shows on screenshots, and whether it looks for new versions.")
        default: ("General", "It has the shortcut, playing responses (answers) out loud, and how LordMouse hears the user.")
        }
    }

    /// "LordMouse settings", "voice settings in LordMouse": which page is meant. Nil for anything else.
    static func ownSettings(_ said: String) -> Int? {
        let words = Language.norm(said).replacingOccurrences(of: "lord mouse", with: "lordmouse").split(separator: " ").map(String.init)
        guard words.contains("lordmouse") else { return nil }
        let pages: [(tab: Int, words: [String])] = [(0, ["voice", "shortcut", "speech", "microphone", "listening", "hearing", "general"]), (7, ["privacy", "update", "updates"]), (2, ["safety", "control", "scrolling"]), (3, ["apps", "sites", "websites"]),
            (4, ["memory", "history"]), (5, ["workflow", "workflows", "schedule", "schedules"]), (6, ["phone", "connection", "connections", "agents", "links"]), (1, ["ai", "model"])]
        // Its name with other words that aren't about its settings is something else, like a folder or a web page about it.
        let plain = ["lordmouse", "lordmouses", "s", "the", "my", "in", "of", "for", "and", "app", "setting", "settings", "options", "preferences", "page"]
        guard words.allSatisfy({ w in plain.contains(w) || pages.contains { $0.words.contains(w) } }) else { return nil }
        // "Open LordMouse" alone is the app itself.
        let page = pages.first { p in words.contains { p.words.contains($0) } }?.tab
        return page ?? (words.contains { ["setting", "settings", "options", "preferences"].contains($0) } ? 0 : nil)
    }

    /// The person's own home folder and the like, which `folders` can't name.
    static func homeFolder(_ n: String) -> URL? {
        ["home folder", "user folder", "home directory"].contains(n) ? FileManager.default.homeDirectoryForCurrentUser : nil
    }
    /// "Music folder": there is an app called Music too, so the word folder says which is meant.
    static func isFolder(_ n: String) -> Bool { folders[n] != nil || homeFolder(n) != nil }
}
