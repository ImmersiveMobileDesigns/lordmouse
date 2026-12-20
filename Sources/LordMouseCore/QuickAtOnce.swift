import Foundation

extension Quick {
    /// Whether a spoken command can be done the moment it is heard, before it is sure that nothing more is coming. Only what does no harm if
    /// more does come: "minimize" may go on with "Chrome", and "scroll down" with "to the comments", which then is a request of its own.
    /// A single word, and what people say to each other as well, waits for the end of the phrase.
    public static func atOnce(_ said: String) -> Bool {
        guard Language.norm(said).split(separator: " ").count > 1, Language.steps(said).count == 1,
              Language.norm(said).range(of: #"\b(?:scroll\w*|page|pages|tab|tabs|browser)\b"#, options: .regularExpression) != nil else { return false }
        return switch find(said)?.act {
        case .scroll?, .edge?, .glide?, .halt?: true
        // "Open a new tab" may go on with what to open in it.
        case .tab(let t)?: ![.close, .new, .reopen].contains(t)
        default: false
        }
    }
}
