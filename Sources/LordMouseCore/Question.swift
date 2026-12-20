import Foundation

/// The small words under a question: where it happens or what a yes leads to, and how long it waits.
extension Engine.Question {
    /// LordMouse's own questions press nothing in an app, so they never say where.
    public var isOwn: Bool { app == "LordMouse" }

    /// An AI agent wants to come in.
    public static func connect(_ v: Visitors.Visitor) -> Self {
        var q = if let name = v.name { Self(action: "Let \(name) use LordMouse until it disconnects", app: "LordMouse", frame: .zero, risky: false) }
        else { Self(action: "Let an AI agent use LordMouse until it disconnects", app: "LordMouse", frame: .zero, risky: false) }
        q.visitor = v; q.needsButton = true
        return q
    }
    /// A lordmouse:// link was opened. Its words are shown in full.
    public static func link(_ request: String) -> Self { fromLink(.init(action: "A link asks LordMouse to do this", app: "LordMouse", frame: .zero, detail: request, risky: false)) }
    /// `with`: what the link puts in the workflow's blanks.
    public static func link(workflow: String, with values: String = "") -> Self { fromLink(.init(action: "A link asks LordMouse to run “\(workflow)”", app: "LordMouse", frame: .zero, detail: values.isEmpty ? nil : values, risky: false)) }
    private static func fromLink(_ q: Self) -> Self { var q = q; q.isLink = true; q.needsButton = true; return q }

    /// The line under the question. A new question of LordMouse's own gets none until it has words of its own here: none is better than wrong ones.
    public var note: String? {
        guard isOwn else { return risky ? String(localized: "In \(app). This may be hard to undo.") : String(localized: "In \(app).") }
        if isPhone { return String(localized: "Only say yes if your phone shows this number. It can then ask LordMouse to do anything you could ask it, from anywhere. Anything risky still asks first. You can remove it in Settings > Connections.") }
        let q = said.english
        if q.hasPrefix("Let ") {
            let line = String(localized: "It can then see and use the apps you allowed. “Ask me first” in Settings > Control applies to what it asks for.")
            return [line, visitor?.doubt].compactMap { $0 }.joined(separator: "\n")
        }
        if q.hasPrefix("A link asks") { return String(localized: "A website or another app can open a link like this. Only go on if you expected it.") }
        if q.hasPrefix("Remember") { return String(localized: "LordMouse will follow this from now on. You can remove it in Settings > Memory.") }
        if q.hasPrefix("Go back to websites") { return String(localized: "Private windows are never looked at. You can turn it off again in Settings > Control.") }
        if q.hasPrefix("Forget everything") { return String(localized: "This clears what you asked LordMouse to remember and your instructions. It can’t be undone.") }
        return nil
    }
    /// The question on the person's phone, which shows no line under it.
    public var onPhone: String {
        app.isEmpty || isOwn ? action : String(localized: "\(action) in \(app)", comment: "A question on the person’s phone: the action, like “Press Send”, and the app.")
    }

    /// What happens when nobody answers. `minutes` is `Run.minutesToAnswer`.
    public static func noAnswer(minutes: Int) -> String {
        minutes == 1 ? String(localized: "No answer in a minute means no.") : String(localized: "No answer in two minutes means no.")
    }
}
