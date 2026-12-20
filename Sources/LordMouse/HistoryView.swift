import AppKit
import LordMouseCore
import SwiftUI

/// Past requests, kept on this Mac only: search them, run one again, or copy a report of what happened.
struct HistoryView: View {
    @ObservedObject var m: Model
    @State private var query = ""
    @State private var entries: [History.Entry] = History.shared.entries
    @State private var selected: UUID?
    @State private var copied = false

    var body: some View {
        NavigationSplitView {
            List(selection: $selected) {
                ForEach(entries) { e in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Image(systemName: e.ok ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(e.ok ? .green : .red).imageScale(.small)
                                .accessibilityLabel(e.ok ? "Worked" : "Didn’t work")
                            Text(e.request).lineLimit(1)
                        }
                        Text(verbatim: "\(e.app) · \(e.date.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2).tag(e.id)
                    .contextMenu {
                        Button("Run Again") { m.again(e.request) }
                        Button("Copy Report") { copy(e) }
                        Divider()
                        Button("Delete") { History.shared.delete(e.id); reload() }
                    }
                }
            }
            .searchable(text: $query, placement: .sidebar, prompt: "Search requests and results")
            .onChange(of: query) { reload() }
            .overlay {
                if entries.isEmpty {
                    ContentUnavailableView(query.isEmpty ? "No requests yet" : "Nothing matches",
                                           systemImage: "clock",
                                           description: Text(query.isEmpty ? (History.keepDays > 0 ? "What you ask LordMouse shows up here. It stays on this Mac." : "History is turned off in Settings > Memory.") : "Try other words."))
                }
            }
            .navigationSplitViewColumnWidth(min: 240, ideal: 280)
        } detail: {
            if let e = entries.first(where: { $0.id == selected }) { detail(e) }
            else { Text("Pick a request to see what LordMouse did.").foregroundStyle(.secondary) }
        }
        .onAppear { reload(); selected = selected ?? entries.first?.id }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in reload() }
    }

    func detail(_ e: History.Entry) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(e.request).font(.title3.weight(.semibold)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    GridRow { Text("When").foregroundStyle(.secondary); Text(e.date.formatted(date: .abbreviated, time: .shortened)) }
                    GridRow { Text("App").foregroundStyle(.secondary); Text(e.app) }
                    GridRow { Text("Asked").foregroundStyle(.secondary); Text(e.via == "typed" ? "Typed" : e.via == "spoken" ? "Spoken" : "By \(e.via)") }
                    GridRow { Text("AI").foregroundStyle(.secondary); Text(e.ai == "This Mac" ? String(localized: "This Mac") : e.ai) }
                    if let t = e.tokens {
                        GridRow {
                            Text("Used").foregroundStyle(.secondary)
                            if let d = e.dollars { Text("\(t.formatted()) tokens, about \(d.formatted(.currency(code: "USD").precision(.fractionLength(4))))") }
                            else { Text("\(t.formatted()) tokens") }
                        }
                    }
                }
                if !e.steps.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Steps").font(.headline)
                        ForEach(Array(e.steps.enumerated()), id: \.offset) { i, s in Text(verbatim: "\(i + 1). \(s)").textSelection(.enabled) }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Result").font(.headline)
                    ForEach(Array(e.results.enumerated()), id: \.offset) { _, r in
                        Label {
                            Text(r.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: icon(r.kind)).foregroundStyle(color(r.kind))
                        }
                    }
                }
                HStack {
                    Button("Run Again") { m.again(e.request) }.help("In the app that’s in front now")
                    Button(copied ? "Copied" : "Copy Report") { copy(e) }.help("Plain text, for a note or a bug report")
                    Button("Save as Workflow…") { saveFlow(e) }.help("Run it again by name, or on a schedule")
                    Spacer()
                    Button("Delete", role: .destructive) { History.shared.delete(e.id); reload() }
                }
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func saveFlow(_ e: History.Entry) {
        let a = NSAlert(); a.messageText = String(localized: "Save as a workflow"); a.informativeText = String(localized: "Give it a name you can say, like “morning setup”. Add more steps or a schedule in Settings > Workflows.")
        let f = NSTextField(frame: .init(x: 0, y: 0, width: 260, height: 24)); f.placeholderString = String(localized: "Name"); a.accessoryView = f
        a.addButton(withTitle: String(localized: "Save")); a.addButton(withTitle: String(localized: "Cancel"))
        a.window.initialFirstResponder = f
        guard a.runModal() == .alertFirstButtonReturn, !f.stringValue.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let steps = e.request.hasPrefix("Workflow: ") ? (Workflows.named(String(e.request.dropFirst(10)))?.steps ?? [e.request]) : [e.request]
        Workflows.save(Workflow(name: f.stringValue.trimmingCharacters(in: .whitespaces), steps: steps))
    }
    func reload() { entries = History.shared.search(query); if selected.map({ id in !entries.contains { $0.id == id } }) ?? true { selected = entries.first?.id } }
    func copy(_ e: History.Entry) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(e.report(version: Model.version), forType: .string)
        copied = true; Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
    }
    func icon(_ k: String) -> String { ["worked": "checkmark.circle.fill", "unsure": "questionmark.circle.fill", "failed": "xmark.circle.fill"][k] ?? "text.bubble.fill" }
    func color(_ k: String) -> Color { ["worked": .green, "unsure": .orange, "failed": .red][k] ?? .accentColor }
}
