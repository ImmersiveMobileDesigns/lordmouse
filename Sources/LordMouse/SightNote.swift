import LordMouseCore
import SwiftUI

/// Under "Let it see the screen": which languages macOS can read in a picture. The list is long, so it opens on a click.
struct SightNote: View {
    @State private var all: [String] = []
    @State private var open = false

    var body: some View {
        HStack {
            Text("Words in pictures can be read in \(all.count) languages on this Mac.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Which Ones?") { open = true }.fixedSize()
                .popover(isPresented: $open, arrowEdge: .trailing) {
                    Text(all, format: .list(type: .and)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(width: 300, alignment: .leading).padding()
                }
        }
        // Asking macOS takes a moment the first time.
        .task { all = await Task.detached { Sight.languages }.value }
        .opacity(all.isEmpty ? 0 : 1)
    }
}
