import AppKit
import LordMouseCore
import SwiftUI

/// Search what you saw: screen memory's words, newest first. With nothing typed it shows the latest.
struct RecallView: View {
    @State var query: String
    @State private var hits: [Recall.Hit] = []
    @State private var picked: Int64?
    @State private var full = ""
    @State private var searching: Task<Void, Never>?
    @State private var busy = false

    var body: some View {
        NavigationSplitView {
            List(hits, selection: $picked) { h in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(h.title.isEmpty ? h.app : h.title).font(.body.weight(.medium)).lineLimit(1)
                        Spacer()
                        Text(h.date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(marked(h.snippet)).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                    Text(h.app + (h.site.map { " · " + $0 } ?? "")).font(.caption).foregroundStyle(.tertiary)
                }
                .padding(.vertical, 3).tag(h.id)
            }
            .overlay {
                if hits.isEmpty {
                    if busy { ProgressView().controlSize(.small) }
                    else if isBlank { ContentUnavailableView("Nothing saved yet", systemImage: "text.magnifyingglass", description: Text(Recall.on ? "What you see from now on shows up here." : "Turn on screen memory in Settings > Memory.")) }
                    else { ContentUnavailableView("Nothing found", systemImage: "text.magnifyingglass", description: Text("Try fewer or different words.")) }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    if !Recall.on { Text("Screen memory is off. This is what was saved before.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                    RecallButtons()
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.bar)
            }
            .navigationSplitViewColumnWidth(min: 300, ideal: 340)
        } detail: {
            if let h = hits.first(where: { $0.id == picked }) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(h.title.isEmpty ? h.app : h.title).font(.title3.weight(.semibold))
                    Text(verbatim: "\(h.app)\(h.site.map { " · " + $0 } ?? "") · \(h.date.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(.secondary)
                    FoundText(text: full, query: query)
                    HStack {
                        Button("Copy Text") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(full, forType: .string) }
                        if let site = h.site, let u = URL(string: "https://" + site) { Button("Open \(site)") { NSWorkspace.shared.open(u) } }
                        Spacer()
                    }
                }
                .padding()
            } else {
                Text("Pick a result to see everything that window said.").foregroundStyle(.secondary)
            }
        }
        .searchable(text: $query, placement: .sidebar, prompt: "Words you remember")
        .onChange(of: query) { find() }
        .onChange(of: picked) { read() }
        .onReceive(NotificationCenter.default.publisher(for: .recallChanged)) { _ in find() }
        .onAppear { find() }
        .onDisappear { searching?.cancel() }
        .frame(minWidth: 760, minHeight: 460)
    }

    private var isBlank: Bool { query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Away from the main thread: everything has to be unlocked to look in it.
    func find() {
        searching?.cancel()
        let q = query
        searching = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            busy = true
            let look = Task.detached(priority: .userInitiated) { Recall.shared.search(q, limit: 100, stop: { Task.isCancelled }) }
            let found = await withTaskCancellationHandler { await look.value } onCancel: { look.cancel() }
            guard !Task.isCancelled else { return }      // the next search shows its own
            hits = found; busy = false
            if picked == nil || !hits.contains(where: { $0.id == picked }) { picked = hits.first?.id }
        }
    }
    private func read() {
        full = ""
        guard let id = picked else { return }
        Task {
            let t = await Task.detached(priority: .userInitiated) { Recall.shared.full(id) }.value
            if picked == id { full = t ?? "" }
        }
    }

    /// «matches» in bold.
    func marked(_ s: String) -> AttributedString {
        var out = AttributedString()
        var rest = Substring(s)
        while let a = rest.firstIndex(of: "«"), let b = rest[a...].firstIndex(of: "»") {
            out += AttributedString(String(rest[..<a]))
            var bold = AttributedString(String(rest[rest.index(after: a)..<b])); bold.inlinePresentationIntent = .stronglyEmphasized
            out += bold
            rest = rest[rest.index(after: b)...]
        }
        out += AttributedString(String(rest))
        return out
    }
}

/// Everything a window said, with the words that were searched for marked, scrolled to the first of them.
private struct FoundText: NSViewRepresentable {
    let text: String, query: String

    func makeNSView(context: Context) -> NSScrollView {
        let s = NSTextView.scrollableTextView(), t = s.documentView as! NSTextView
        t.isEditable = false; t.drawsBackground = false; s.drawsBackground = false; t.textContainerInset = .init(width: 0, height: 4)
        return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) {
        guard let t = s.documentView as? NSTextView, context.coordinator.shown != [text, query] else { return }
        context.coordinator.shown = [text, query]
        let a = NSMutableAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: NSColor.labelColor])
        let found = Recall.found(query, in: text)
        for r in found { a.addAttributes([.backgroundColor: NSColor.findHighlightColor, .foregroundColor: NSColor.black], range: r) }
        t.textStorage?.setAttributedString(a)
        t.scrollToBeginningOfDocument(nil)
        // Once it has its size.
        if let r = found.first { DispatchQueue.main.async { t.scrollRangeToVisible(r) } }
    }
    func makeCoordinator() -> Shown { Shown() }
    final class Shown { var shown: [String] = [] }
}

/// The same in Settings and in the search window: what can be done with what was saved, on or off, and what is wrong if it can't be read.
struct RecallButtons: View {
    /// Opens the search window. Nil in that window itself.
    var search: (() -> Void)?
    var on = Recall.on
    @State private var kept = false
    @State private var trouble = Recall.shared.trouble
    @State private var stays = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let trouble {
                Label { Text(words(trouble)).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }.font(.callout)
                Button("Try Again") { act { Recall.shared.tryAgain(); return true } }
            }
            if stays { Text("Some of it couldn’t be deleted. Try again in a moment.").font(.callout).foregroundStyle(.red) }
            if on || kept || trouble != nil {
                HStack {
                    if let search { Button("Search…", action: search).disabled(!kept) }
                    Button("Forget the Last Hour") { act { Recall.shared.forget(since: Date().addingTimeInterval(-3600)) } }.disabled(!kept || trouble == .broken)
                    Button("Delete All…", role: .destructive) { if Self.sure() { act { Recall.shared.clear() } } }.disabled(!kept)
                }
            }
        }
        .onAppear { look() }
        .onReceive(NotificationCenter.default.publisher(for: .recallChanged)) { _ in look() }
    }

    private func act(_ work: @escaping @Sendable () -> Bool) {
        Task { stays = await !Task.detached(priority: .userInitiated, operation: work).value; look() }
    }
    private func look() {
        Task { kept = await Task.detached(priority: .userInitiated) { !Recall.shared.isEmpty }.value; trouble = Recall.shared.trouble }
    }
    private func words(_ t: RecallTrouble) -> LocalizedStringKey {
        switch t {
        case .refused: "macOS didn’t let LordMouse use the key to your screen memory, so nothing is saved or found now. Nothing was deleted. Try again, and choose Allow if macOS asks."
        case .lost: "The key to your screen memory is gone from your Keychain, so what was saved can’t be read, and nothing new is saved. Nothing was deleted. To start again, delete it all."
        case .broken: "The file with your screen memory can’t be read. Nothing was deleted. Try again, or delete it all to start again."
        }
    }
    static func sure() -> Bool {
        let a = NSAlert(); a.messageText = String(localized: "Delete all of screen memory?"); a.informativeText = String(localized: "It can’t be undone.")
        a.addButton(withTitle: String(localized: "Delete")); a.addButton(withTitle: String(localized: "Cancel"))
        return a.runModal() == .alertFirstButtonReturn
    }
}
