import AppKit
import LordMouseCore
import SwiftUI
import UniformTypeIdentifiers

/// Ready-made ones to start from. Every request in them works without an AI, in every language: a test reads the translations.
enum Examples {
    static var all: [Workflow] {
        [Workflow(name: String(localized: "Look It Up", comment: "A ready-made workflow’s name."), steps: [String(localized: "search Wikipedia for {topic}", comment: "A request in a ready-made workflow. LordMouse must understand it, so use an everyday command. The words in { } are a blank’s name: translate them, keep the braces."), String(localized: "search YouTube for {topic}", comment: "A request in a ready-made workflow. LordMouse must understand it. Translate the words in { }, keep the braces.")]),
         Workflow(name: String(localized: "Quick Note", comment: "A ready-made workflow’s name."), steps: [String(localized: "open Notes", comment: "A request in a ready-made workflow. LordMouse must understand it."), String(localized: "press cmd+n", comment: "A request in a ready-made workflow. LordMouse must understand it."), String(localized: "type {note}", comment: "A request in a ready-made workflow. LordMouse must understand it. Translate the word in { }, keep the braces.")]),
         Workflow(name: String(localized: "Picture in a Note", comment: "A ready-made workflow’s name: a picture of the window goes into a new note."), steps: [String(localized: "take a screenshot", comment: "A request in a ready-made workflow. LordMouse must understand it."), String(localized: "open Notes"), String(localized: "press cmd+n"), String(localized: "paste", comment: "A request in a ready-made workflow. LordMouse must understand it.")]),
         Workflow(name: String(localized: "Start of the Day", comment: "A ready-made workflow’s name."), steps: [String(localized: "open Mail", comment: "A request in a ready-made workflow. LordMouse must understand it."), String(localized: "open Calendar", comment: "A request in a ready-made workflow. LordMouse must understand it."), String(localized: "open Reminders", comment: "A request in a ready-made workflow. LordMouse must understand it.")]),
         Workflow(name: String(localized: "Is the Website Up?", comment: "A ready-made workflow’s name."), steps: [String(localized: "open {website=apple.com}", comment: "A request in a ready-made workflow. LordMouse must understand it. Translate the word before the = sign, keep the braces."), String(localized: "expect “{words=Apple}”", comment: "A request in a ready-made workflow: LordMouse goes on only once the words are on screen. It must understand it. Translate the word before the = sign, keep the braces and use quotation marks.")])]
    }
}

/// Saved requests: run by name, from the menu, from a link, or on a schedule.
struct WorkflowsView: View {
    @ObservedObject var m: Model
    @State private var flows = Workflows.all
    @State private var editing: Editing?
    struct Editing: Identifiable { var flow: Workflow, fromFile = false; var id: UUID { flow.id } }

    var body: some View {
        Form {
            Section {
                if flows.isEmpty {
                    Text("A workflow is a list of requests LordMouse does in order, like “open Mail”, then “show today’s unread messages”. Save one here or from History.")
                        .modifier(Small())
                }
                ForEach(flows) { w in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.name).font(.body.weight(.medium))
                            Text(verbatim: ([String(localized: "\(w.steps.count) steps")] + [asks(w), w.schedule?.label].compactMap { $0 }).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Run") { m.run(w) }
                        Button("Edit") { editing = .init(flow: w) }
                        Button("Share…") { share(w) }.help("Save it as a file somebody else can open")
                    }
                }
                HStack {
                    Button("New Workflow…") { editing = .init(flow: Workflow(name: "", steps: [])) }
                    Menu("Start from an Example") {
                        ForEach(Examples.all) { w in Button(w.name) { editing = .init(flow: Workflow(name: Workflows.free(w.name), steps: w.steps)) } }
                    }.fixedSize()
                    Button("Open a File…") { openFile() }.help("A workflow somebody shared with you")
                }
            } header: { Text("Workflows") } footer: {
                Text("Run one by saying or typing its name, like “run Morning setup”, from the LordMouse menu, by asking Siri “Run Morning setup in LordMouse”, or with a link such as lordmouse://run?workflow=Morning%20setup.")
                    .modifier(Small())
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editing) { e in
            WorkflowEditor(flow: e.flow, fromFile: e.fromFile) { saved in
                if let saved { Workflows.save(saved) }
                flows = Workflows.all; editing = nil
            } delete: { Workflows.delete(e.flow.id); flows = Workflows.all; editing = nil }
        }
        .onAppear { flows = Workflows.all }
    }

    private func asks(_ w: Workflow) -> String? {
        let need = Workflows.Call(w).missing.map(\.name)
        return need.isEmpty ? nil : String(localized: "asks for \(need.formatted(.list(type: .and)))", comment: "Under a workflow’s name, after “3 steps”: the blanks it asks for, like “client and month”.")
    }

    static let kind = UTType.json
    private func share(_ w: Workflow) {
        guard let data = try? Workflows.file(w) else { return }
        let p = NSSavePanel()
        p.allowedContentTypes = [Self.kind]; p.nameFieldStringValue = w.name.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-") + ".lordmouse.json"
        p.message = String(localized: "The file holds the workflow’s name and its requests, with any usual answers in them. Not its schedule.")
        guard p.runModal() == .OK, let u = p.url else { return }
        do { try data.write(to: u, options: .atomic) } catch { tell(error) }
    }
    private func openFile() {
        let p = NSOpenPanel(); p.allowedContentTypes = [Self.kind]
        guard p.runModal() == .OK, let u = p.url else { return }
        do {
            var w = try Workflows.opened(try Data(contentsOf: u)); w.name = Workflows.free(w.name)
            editing = .init(flow: w, fromFile: true)
        } catch { tell(error) }
    }
    private func tell(_ e: any Error) { let a = NSAlert(); a.messageText = e.localizedDescription; a.runModal() }
}

/// The small words under a section. macOS puts them on the right from the second line on, unless told.
struct Small: ViewModifier {
    var color = Color.secondary
    func body(content: Content) -> some View {
        content.font(.callout).foregroundStyle(color).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WorkflowEditor: View {
    @State var flow: Workflow
    /// Somebody else wrote it, and the person hasn't saved it yet.
    var fromFile = false
    let done: (Workflow?) -> Void
    let delete: () -> Void
    @State private var steps = ""
    @State private var scheduled = false
    @State private var repeats = Workflow.Schedule.Repeat.weekdays
    @State private var time = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
    @State private var weekday = 2
    @State private var day = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                if fromFile {
                    Label("This came from a file. Read every request before you save it: LordMouse does them as if you had typed them.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                TextField("Name", text: $flow.name, prompt: Text("Morning setup"))
                Section {
                    TextEditor(text: $steps).font(.body).frame(minHeight: 120).scrollContentBackground(.hidden)
                    if !needs.isEmpty {
                        Label(asks, systemImage: "questionmark.bubble").font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                } header: { Text("Requests, one per line") } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Each runs like something you typed, in the app in front at the time. It stops at the first one that doesn’t work, and “Ask me first” in Settings > Control applies.")
                        Text("**Blanks:** put what changes each time in braces. “search for {client}” asks you for the client. With {client=Acme} it’s Acme, unless you say something else.")
                        Text("**Checks:** a line like **expect “Sent”** waits up to 30 seconds for that text on screen. If it doesn’t come up, the rest isn’t done.", comment: "“expect “Sent”” is something people type, so LordMouse must understand the translation. Use quotation marks around the word for Sent.")
                    }
                    .modifier(Small())
                }
                Section {
                    Toggle("Run on a schedule", isOn: $scheduled)
                    if scheduled {
                        Picker("Repeat", selection: $repeats) { ForEach(Workflow.Schedule.Repeat.allCases, id: \.self) { Text($0.label).tag($0) } }
                        if repeats == .weekly {
                            Picker("On", selection: $weekday) { ForEach(1...7, id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1]).tag($0) } }
                        }
                        if repeats == .once { DatePicker("Day", selection: $day, in: Date()..., displayedComponents: .date) }
                        DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                        if needs.isEmpty, let next = saved.schedule?.nextWords() { Text(verbatim: next.words.text).modifier(Small(color: next.coming ? .primary : .orange)) }
                        if !needs.isEmpty {
                            Text("Nobody is asked on a schedule, so every blank needs a usual answer, like {\(needs[0])=…}.").modifier(Small(color: .orange))
                        }
                        Text("Runs while LordMouse is open and the Mac is unlocked, after a 10-second countdown you can skip. If you don’t answer a question, the answer is no.")
                            .modifier(Small())
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                if !flow.name.isEmpty, Workflows.all.contains(where: { $0.id == flow.id }) { Button("Delete", role: .destructive) { delete() } }
                Spacer()
                Button("Cancel") { done(nil) }.keyboardShortcut(.cancelAction)
                Button("Save") { done(saved) }.keyboardShortcut(fromFile ? nil : .defaultAction).disabled(name.isEmpty || lines.isEmpty || (scheduled && !needs.isEmpty))
            }
            .padding()
        }
        .frame(width: 540, height: 640)
        .onAppear {
            steps = flow.steps.joined(separator: "\n")
            if let s = flow.schedule {
                scheduled = true; repeats = s.repeats; weekday = s.weekday; day = s.day ?? Date()
                time = Calendar.current.date(bySettingHour: s.hour, minute: s.minute, second: 0, of: Date()) ?? time
            }
        }
    }

    private var name: String { flow.name.trimmingCharacters(in: .whitespaces) }
    /// The blanks it will ask for.
    private var needs: [String] { Workflows.Call(Workflow(name: name, steps: lines)).missing.map(\.name) }
    private var asks: String {
        let list = needs.formatted(.list(type: .and))
        return name.isEmpty ? String(localized: "Asks for \(list) each time.", comment: "The blanks a workflow asks for, like “client and month”.")
            : String(localized: "Asks for \(list) each time. Or say it right away: “run \(name) with \(needs[0]): …”.", comment: "The blanks a workflow asks for, then something people can say to LordMouse. It must understand it: the word for “run”, the workflow’s name, and a word like “with” or “for”.")
    }
    var lines: [String] { steps.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    var saved: Workflow {
        var w = flow
        w.name = name; w.steps = lines
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        let new = scheduled ? Workflow.Schedule(repeats: repeats, hour: c.hour ?? 9, minute: c.minute ?? 0, weekday: weekday, day: repeats == .once ? day : nil) : nil
        if new != w.schedule { w.lastRun = Date() }        // a new time counts from now, so saving never runs it at once
        w.schedule = new
        return w
    }
}
