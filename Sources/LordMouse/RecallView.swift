import AppKit
import LordMouseCore
import SwiftUI

/// Search what you saw: screen memory's words, newest first.
struct RecallView: View {
    @State var query: String
    @State private var hits: [Recall.Hit] = []
    @State private var picked: Int64?
    @State private var full = ""
    @State private var searching: Task<Void, Never>?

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
                    ContentUnavailableView(query.isEmpty ? "Search what you saw" : "Nothing found",
                                           systemImage: "text.magnifyingglass",
                                           description: Text(query.isEmpty ? "Type a few words you remember. Put an exact phrase in quotes." : "Try fewer or different words."))
                }
            }
            .navigationSplitViewColumnWidth(min: 280, ideal: 340)
        } detail: {
            if let h = hits.first(where: { $0.id == picked }) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(h.title.isEmpty ? h.app : h.title).font(.title3.weight(.semibold))
                    Text(verbatim: "\(h.app)\(h.site.map { " · " + $0 } ?? "") · \(h.date.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(.secondary)
                    ScrollView { Text(full).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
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
        .onChange(of: picked) { full = picked.flatMap(Recall.shared.full) ?? "" }
        .onAppear { find() }
        .frame(minWidth: 760, minHeight: 460)
    }

    func find() {
        searching?.cancel()
        let q = query
        searching = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            hits = q.trimmingCharacters(in: .whitespaces).isEmpty ? [] : Recall.shared.search(q, limit: 100)
            if picked == nil || !hits.contains(where: { $0.id == picked }) { picked = hits.first?.id }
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
