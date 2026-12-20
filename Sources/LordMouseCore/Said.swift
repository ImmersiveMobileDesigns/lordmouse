import Foundation

/// Something LordMouse tells the person, in the language of its windows, together with the same words in English.
///
/// The person gets `text`. The AI, other agents, tests and the code's own checks get `english`, so what they read never
/// depends on the person's language. The words are looked up in the app's Localizable.xcstrings. The command line and
/// the MCP helper have none, so there both are English.
public struct Said: Equatable, Sendable {
    public let text: String, english: String

    /// `Said("Pressed \(name)")`. The words are put together twice, once for each language, so a word inside them that
    /// also differs, like `Control.named`, comes out right in both.
    public init(_ words: @autoclosure () -> String.LocalizationValue) {
        text = Said.$inEnglish.withValue(false) { String(localized: words()) }
        english = Said.$inEnglish.withValue(true) { String(localized: words(), table: "English", locale: Locale(identifier: "en_US")) }      // there is no such table: the English is in the code
    }
    /// A name that may differ between the two, like `Control.named`.
    init(name: @autoclosure () -> String) {
        text = Said.$inEnglish.withValue(false) { name() }
        english = Said.$inEnglish.withValue(true) { name() }
    }
    /// Words that are the same for everyone: the person's own, an app's, or the AI's answer.
    public init(verbatim words: String) { text = words; english = words }

    /// Another sentence after this one. Chinese and Japanese put no space between them.
    public func then(_ more: Said?) -> Said {
        guard let more else { return self }
        let joined = text.last.map { "。！？".contains($0) } == true
        return Said(text: text + (joined ? "" : " ") + more.text, english: english + " " + more.english)
    }
    init(text: String, english: String) { self.text = text; self.english = english }

    /// True while the English is put together.
    @TaskLocal static var inEnglish = false
    /// These words inside other ones: `Said("Your turn: \(step.words).")`.
    public var words: String { Said.inEnglish ? english : text }
}

public enum Outcome: Equatable, Sendable {
    case worked(Said)
    case nothingChanged(Said)
    case failed(Said)
    case answer(Said)                  // a reply to a question; nothing was pressed

    public static func worked(_ words: @autoclosure () -> String.LocalizationValue) -> Outcome { .worked(Said(words())) }
    public static func nothingChanged(_ words: @autoclosure () -> String.LocalizationValue) -> Outcome { .nothingChanged(Said(words())) }
    public static func failed(_ words: @autoclosure () -> String.LocalizationValue) -> Outcome { .failed(Said(words())) }
    /// What an AI answered, or LordMouse asks, in the words it is given in.
    public static func answer(_ words: String) -> Outcome { .answer(Said(verbatim: words)) }
    public static func failed(_ e: any Error) -> Outcome { .failed((e as? any Telling)?.said ?? Said(verbatim: e.localizedDescription)) }

    public var ok: Bool { switch self { case .worked, .answer: return true; default: return false } }
    public var said: Said { switch self { case .worked(let s), .nothingChanged(let s), .failed(let s), .answer(let s): return s } }
    /// For the person.
    public var message: String { said.text }
    /// For the AI, other agents and checks.
    public var english: String { said.english }

    public static let stopped = Outcome.failed(Said("Stopped."))
    /// The person stopped it or said no, so it isn't something that went wrong.
    public var wasStopped: Bool { if case .failed(let s) = self { return s.english == Outcome.stopped.english || s.english.hasPrefix("Cancelled") }; return false }
    /// Guide Mode left this step for the person and shows where.
    public static func here(_ name: @autoclosure () -> String) -> Outcome { .worked("It's here: \(name()). Guide Mode does nothing itself.") }
    public var onlyShown: Bool { if case .worked(let s) = self { return s.english.hasPrefix("It's here:") }; return false }
}

/// Something that went wrong and can say so in both.
protocol Telling: LocalizedError { var said: Said { get } }
extension Telling { public var errorDescription: String? { said.text } }

extension Control {
    /// Its name inside a message. Where the app gives none, the words for that are the person's.
    var named: String { Control.inWords(leaf) }
    /// The same with the menu it's in.
    var fullName: String { Control.inWords(label) }

    private static func inWords(_ label: String) -> String {
        if label == Screen.textBox { return Said("the text box").words }
        if label == Screen.textArea { return Said("Text area").words }
        if label == Screen.redButton { return Said("Close window (red button)").words }
        if label == Screen.noName { return Said("(no name)").words }
        if label.hasPrefix(Screen.noName + " by ") { return Said("(no name) by \(String(label.dropFirst(Screen.noName.count + 4)))").words }
        return label
    }
}

/// The steps LordMouse asks about before it takes them, and shows in Guide Mode. In every language they are worded so
/// that they can stand alone, before a question mark, and after "Your turn:".
enum Step {
    static func press(_ c: Control, how: String = "press", off: Bool = false) -> Said {
        if c.seen != nil { return click(c.leaf, right: how == "right", count: how == "double" ? 2 : 1) }
        if c.label.hasPrefix(Screen.noName) {
            return switch how {
            case "right": Said("Right-click \(c.kindInWords) the app didn't name")
            case "double": Said("Double-click \(c.kindInWords) the app didn't name")
            default: Said("Press \(c.kindInWords) the app didn't name")
            }
        }
        return how == "right" ? Said("Right-click \(c.fullName)") : how == "double" ? Said("Double-click \(c.fullName)")
            : off ? Said("Turn off \(c.fullName)") : c.isMenu ? Said("Choose \(c.fullName)") : Said("Press \(c.fullName)")
    }
    static func click(_ name: String, right: Bool, count: Int) -> Said {
        right ? Said("Right-click \(name)") : count >= 2 ? Said("Double-click \(name)") : Said("Click \(name)")
    }
    static func keys(_ keys: String, times: Int = 1) -> Said { times > 1 ? Said("Press \(keys) \(times) times") : Said("Press \(keys)") }
    static func open(_ name: String) -> Said { Said("Open \(name)") }
    static func scroll(_ d: Language.Direction) -> Said {
        switch d { case .up: Said("Scroll up"); case .down: Said("Scroll down"); case .top: Said("Scroll to the top"); case .bottom: Said("Scroll to the bottom") }
    }
    static func look(for words: String) -> Said { Said("Check that “\(words)” is there") }
    static func picture(_ of: Control?) -> Said { of.map { c in Said("Take a picture of \(c.named)") } ?? Said("Take a picture of the window") }
    static func email(_ to: String) -> Said { to.isEmpty ? Said("Start an email") : Said("Start an email to \(to)") }
    static func drag(_ name: String, onto: String?) -> Said { onto.map { o in Said("Drag \(name) onto \(o)") } ?? Said("Drag \(name)") }
    static func paste(into f: Control?) -> Said { f.map { f in Said("Paste this in \(f.named)") } ?? Said("Paste this") }
}
