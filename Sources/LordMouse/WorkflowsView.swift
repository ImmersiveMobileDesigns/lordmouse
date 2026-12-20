import AppKit
import LordMouseCore
import SwiftUI

/// Saved requests: run by name, from the menu, from a link, or on a schedule.
struct WorkflowsView: View {
    @ObservedObject var m: Model
    @State private var flows = Workflows.all
    @State private var editing: Workflow?

    var body: some View {
        Form {
            Section {
                if flows.isEmpty {
                    Text("A workflow is a list of requests LordMouse does in order, like “open Mail”, then “show today’s unread messages”. Save one here or from History.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(flows) { w in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.name).font(.body.weight(.medium))
                            Text(verbatim: String(localized: "\(w.steps.count) steps") + (w.schedule.map { " · " + $0.label } ?? "")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Run") { m.run(w) }
                        Button("Edit") { editing = w }
                    }
                }
                Button("New Workflow…") { editing = Workflow(name: "", steps: []) }
            } header: { Text("Workflows") } footer: {
                Text("Run one by saying or typing its name, like “run Morning setup”, from the LordMouse menu, by asking Siri “Run Morning setup in LordMouse”, or with a link such as lordmouse://run?workflow=Morning%20setup.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editing) { w in
            WorkflowEditor(flow: w) { saved in
                if let saved { Workflows.save(saved) }
                flows = Workflows.all; editing = nil
            } delete: { Workflows.delete(w.id); flows = Workflows.all; editing = nil }
        }
        .onAppear { flows = Workflows.all }
    }
}

struct WorkflowEditor: View {
    @State var flow: Workflow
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
                TextField("Name", text: $flow.name, prompt: Text("Morning setup"))
                Section {
                    TextEditor(text: $steps).font(.body).frame(minHeight: 120).scrollContentBackground(.hidden)
                } header: { Text("Requests, one per line") } footer: {
                    Text("Each runs like something you typed, in the app in front at the time. It stops at the first one that doesn’t work, and anything risky still asks you.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
                        Text("Runs while LordMouse is open and the Mac is unlocked, after a 10-second countdown you can skip. If you don’t answer a question, the answer is no.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                if !flow.name.isEmpty, Workflows.all.contains(where: { $0.id == flow.id }) { Button("Delete", role: .destructive) { delete() } }
                Spacer()
                Button("Cancel") { done(nil) }.keyboardShortcut(.cancelAction)
                Button("Save") { done(saved) }.keyboardShortcut(.defaultAction).disabled(flow.name.trimmingCharacters(in: .whitespaces).isEmpty || lines.isEmpty)
            }
            .padding()
        }
        .frame(width: 520, height: 560)
        .onAppear {
            steps = flow.steps.joined(separator: "\n")
            if let s = flow.schedule {
                scheduled = true; repeats = s.repeats; weekday = s.weekday; day = s.day ?? Date()
                time = Calendar.current.date(bySettingHour: s.hour, minute: s.minute, second: 0, of: Date()) ?? time
            }
        }
    }

    var lines: [String] { steps.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    var saved: Workflow {
        var w = flow
        w.name = w.name.trimmingCharacters(in: .whitespaces); w.steps = lines
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        let new = scheduled ? Workflow.Schedule(repeats: repeats, hour: c.hour ?? 9, minute: c.minute ?? 0, weekday: weekday, day: repeats == .once ? day : nil) : nil
        if new != w.schedule { w.lastRun = Date() }        // a new time counts from now, so saving never runs it at once
        w.schedule = new
        return w
    }
}
