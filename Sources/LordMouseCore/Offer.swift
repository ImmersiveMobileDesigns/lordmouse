import Foundation

/// A next step the AI offers under its answer. Pressing its button counts as the person asking for it in their own words,
/// so there is only a button when every one of those words is on screen.
public enum Offer {
    /// About eight lines in the narrowest panel.
    static let longest = 400, mostLines = 8

    /// Whether the whole request can be shown: not too long, and with nothing in it that can't be seen.
    public static func fits(_ request: String) -> Bool {
        guard request.count <= longest, request.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count <= mostLines else { return false }
        return !request.unicodeScalars.contains(where: unseen)
    }

    /// Characters that take no room or turn the text around: words can hide behind them. The two joiners are part of emoji and Hindi.
    private static func unseen(_ c: Unicode.Scalar) -> Bool {
        if c == "\n" || c == "\u{200C}" || c == "\u{200D}" { return false }
        return [.control, .format, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator].contains(c.properties.generalCategory)
    }
}
