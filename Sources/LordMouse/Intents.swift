import AppIntents
import AppKit
import LordMouseCore

/// Siri, Shortcuts and Spotlight: "Ask LordMouse", "Run Morning setup in LordMouse".
/// Requests run exactly like typed ones: the same rules, and anything risky asks on screen first.

struct AskIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask LordMouse"
    static let description = IntentDescription("Do something in the app in front, like “reply to this email saying thanks” or “turn on dark mode”.")
    static let openAppWhenRun = false

    @Parameter(title: "Request", requestValueDialog: "What should LordMouse do?")
    var request: String

    static var parameterSummary: some ParameterSummary { Summary("Ask LordMouse to \(\.$request)") }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard let m = (NSApp.delegate as? AppDelegate)?.model else { throw Failure("LordMouse isn't running.") }
        let said = await m.fromSiri(request)
        return .result(value: said, dialog: "\(said)")
    }
}

struct RunWorkflowIntent: AppIntent {
    static let title: LocalizedStringResource = "Run a LordMouse Workflow"
    static let description = IntentDescription("Runs one of your saved LordMouse workflows.")
    static let openAppWhenRun = false

    @Parameter(title: "Workflow") var workflow: WorkflowEntity
    @Parameter(title: "Fill In", description: "What goes in the workflow’s blanks, like “Acme” or “client: Acme, month: March”. LordMouse asks if one is missing.")
    var details: String?

    static var parameterSummary: some ParameterSummary { Summary("Run \(\.$workflow)") { \.$details } }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let m = (NSApp.delegate as? AppDelegate)?.model else { throw Failure("LordMouse isn't running.") }
        guard let w = Workflows.all.first(where: { $0.id == workflow.id }) else { throw Failure("That workflow is gone. Pick another.") }
        let c = Workflows.Call(w).filling(details ?? ""), need = c.missing
        if need.count == 1, details == nil { throw $details.needsValueError("What should “\(need[0].name)” be?") }
        if !need.isEmpty { throw $details.needsValueError("Say what goes in each blank, like “\(c.workflow.blanks.map { "\($0.name): …" }.joined(separator: ", "))”.") }
        guard !Model.locked else { throw Failure(Model.isLocked) }
        guard m.mayStart(.outside) else { throw Failure("LordMouse is busy. Try again in a moment.") }
        m.run(c)
        return .result(dialog: "Running \(w.name).")
    }
}

struct WorkflowEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Workflow"
    static let defaultQuery = WorkflowQuery()
    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct WorkflowQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [WorkflowEntity] { all.filter { identifiers.contains($0.id) } }
    func entities(matching string: String) async throws -> [WorkflowEntity] { all.filter { $0.name.localizedCaseInsensitiveContains(string) } }
    func suggestedEntities() async throws -> [WorkflowEntity] { all }
    var all: [WorkflowEntity] { Workflows.all.map { WorkflowEntity(id: $0.id, name: $0.name) } }
}

struct LordMouseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskIntent(), phrases: ["Ask \(.applicationName)", "Tell \(.applicationName) to do something", "Use \(.applicationName)"],
                    shortTitle: "Ask LordMouse", systemImageName: "cursorarrow.rays")
        AppShortcut(intent: RunWorkflowIntent(), phrases: ["Run \(\.$workflow) in \(.applicationName)", "Start \(\.$workflow) with \(.applicationName)"],
                    shortTitle: "Run a Workflow", systemImageName: "list.bullet.rectangle")
    }
    static let shortcutTileColor: ShortcutTileColor = .purple
}

struct Failure: Error, CustomLocalizedStringResourceConvertible {
    let text: String
    init(_ t: String) { text = t }
    var localizedStringResource: LocalizedStringResource { "\(text)" }
}
