import LordMouseCore
import SwiftUI

/// Small parts of the Settings window that are more than one line.

/// Something LordMouse was asked to remember, which can be corrected where it stands.
struct NoteRow: View {
    let note: Memory.Note
    let changed: () -> Void
    @State private var text = ""
    @FocusState private var writing: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                TextField("Note", text: $text, axis: .vertical).labelsHidden().textFieldStyle(.plain).multilineTextAlignment(.leading)
                    .focused($writing).onSubmit { save() }.help("Click to change it")
                Text(verbatim: (note.appName.map { String(localized: "In \($0)") } ?? String(localized: "Everywhere")) + " · " + note.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Forget") { text = note.text; Memory.forget(note.id); changed() }
        }
        .onAppear { text = note.text }
        .onChange(of: note.text) { if !writing { text = note.text } }
        // Clicking somewhere else or closing the window keeps what was written too.
        .onChange(of: writing) { if !writing { save() } }
        .onDisappear { save() }
    }
    private func save() {
        guard text != note.text else { return }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { text = note.text } else { Memory.change(note.id, to: text); changed() }
    }
}

/// The empty row under the notes.
struct AddNote: View {
    let changed: () -> Void
    @State private var text = ""
    @FocusState private var writing: Bool

    var body: some View {
        HStack {
            TextField("Add a note", text: $text, prompt: Text("Add a note")).labelsHidden().textFieldStyle(.plain).multilineTextAlignment(.leading).focused($writing).onSubmit { add() }
            Button("Add") { add() }.disabled(blank)
        }
        .onChange(of: writing) { if !writing { add() } }
        .onDisappear { add() }
    }
    private var blank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private func add() {
        guard !blank else { return }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        if !Memory.has(t) { Memory.remember(t); changed() }
    }
}

extension View {
    /// Asks before something is kept for fewer days, when that deletes what is older. `days` is the new number while it asks.
    func asksToDelete(_ days: Binding<Int?>, yes: @escaping (Int) -> Void) -> some View {
        confirmationDialog(days.wrappedValue == 0 ? "Delete all of it?" : "Delete what is older than that?", isPresented: Binding(get: { days.wrappedValue != nil }, set: { if !$0 { days.wrappedValue = nil } }), presenting: days.wrappedValue) { n in
            Button(n == 0 ? "Delete All" : "Delete Older", role: .destructive) { yes(n) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("It can’t be undone.") }
    }
    /// The ring around the box that needs filling in before the AI can be used.
    @ViewBuilder func ring(_ on: Bool) -> some View {
        if on { padding(4).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Brand.amber, lineWidth: 2)) } else { self }
    }
}

extension SettingsModel {
    /// Fewer days wait for a yes when something would go.
    func keep(history days: Int) { if Keeping.deletes(days: days, oldest: History.shared.entries.map(\.date).min()) { fewerHistory = days } else { keepDays = days } }
    func keep(recall days: Int) { if Keeping.deletes(days: days, oldest: Recall.shared.oldest) { fewerRecall = days } else { recallDays = days } }
}

extension SettingsView {
    /// What to do at the box with the ring around it.
    @ViewBuilder func help(_ at: Preferences.Missing) -> some View {
        if s.fix == at {
            Group {
                switch at {
                case .program: Text("This AI isn’t ready yet. Start with step 1.")
                case .key: Text("Paste your key in the highlighted box, then press Save.")
                case .model: Text("Type a model’s name in the highlighted box, or press Choose to pick one.")
                case .address: Text("Check the server address in the highlighted box, then press Check connection.")
                }
            }
            .modifier(Small(color: .primary))
        }
    }
}

/// Listening with the person's own key, under Talking.
struct OwnKeyRows: View {
    @ObservedObject var s: SettingsModel
    @State private var key = ""
    @State private var hasKey = false
    /// Writing a new key over the saved one.
    @State private var replacing = false
    @State private var notSaved = false

    var body: some View {
        Group {
            Picker("Listen with your own key", selection: $s.ownKey) {
                Text("This Mac only").tag("")
                ForEach(OwnKey.services, id: \.provider) { Text(verbatim: $0.provider.shortLabel).tag($0.provider.rawValue) }
            }
            // A key typed for one service is never saved for another.
            .onChange(of: s.ownKey) { key = ""; replacing = false; notSaved = false; look() }
            if let o = OwnKey.chosen(s.ownKey) { rows(o.provider, elsewhere: OwnKey.ownAddress(o)) }
            else { small("Have OpenAI or Groq write down what you say with the shortcut held, on your own key. It can hear better than this Mac. It costs a little, and your voice goes to that company.") }
        }
        .onAppear { look() }
        .onReceive(NotificationCenter.default.publisher(for: .keysChanged)) { _ in look() }
    }

    @ViewBuilder private func rows(_ p: Cloud.Provider, elsewhere: Bool) -> some View {
        if elsewhere { small("Settings > AI has your own address for \(p.shortLabel), so that key isn’t sent anywhere else. This Mac listens.") }
        else {
            if hasKey { small("On. What you say with the shortcut held goes to \(p.companyLabel). This Mac hears the rest, and also checks every yes, listens while a task runs, and takes over if that can’t be reached.") }
            else { small("This Mac listens until you add a key.") }
            LabeledContent("Your \(p.shortLabel) key") {
                if hasKey, !replacing { HStack { Text("Saved in your keychain").foregroundStyle(.secondary); Button("Change…") { replacing = true } } }
                else {
                    HStack {
                        SecureField("Paste your key", text: $key, prompt: Text("Paste your key")).labelsHidden().onSubmit { save(p) }
                        Button("Save") { save(p) }.disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if replacing { Button("Cancel") { key = ""; replacing = false } }
                    }
                }
            }
            if notSaved { Text(verbatim: SettingsModel.notSaved).modifier(Small(color: .red)) }
            small("It’s the same key as in Settings > AI.")
            if !hasKey, let page = p.keyPage { Link("Get your \(p.shortLabel) key…", destination: page).font(.callout) }
            // Also here: with no cloud AI chosen, the AI tab doesn't show it.
            Toggle("Monthly limit", isOn: $s.capOn)
            if s.capOn {
                LabeledContent("Stop at") {
                    HStack { TextField("", value: $s.cap, format: .currency(code: "USD")).labelsHidden().frame(width: 90); Text("a month").foregroundStyle(.secondary) }
                }
            }
            small("It counts what a cloud AI costs too. When it’s reached, this Mac listens.")
        }
    }
    private func look() { hasKey = OwnKey.chosen(s.ownKey).map { Keys.has($0.provider) } ?? false; if !hasKey { replacing = false } }
    private func save(_ p: Cloud.Provider) {
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        notSaved = !Keys.set(key, for: p)
        guard !notSaved else { return }
        key = ""; replacing = false
        NotificationCenter.default.post(name: .keysChanged, object: nil)
    }
    private func small(_ t: LocalizedStringKey) -> some View { Text(t).modifier(Small()) }
}
