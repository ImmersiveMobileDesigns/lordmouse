import SwiftUI

/// "iPhone" or "iPad", for sentences about the thing in your hand.
@MainActor private var device: String { UIDevice.current.model }
private let site = URL(string: "https://lordmouse.com")!

struct RootView: View {
    @EnvironmentObject var link: MacLink
    var body: some View {
        NavigationStack {
            Group {
                switch link.stage {
                case .unpaired, .denied: PairView()
                case .waiting(let check): WaitView(check: check)
                case .ready, .offline, .connecting: RemoteView()
                }
            }
            .navigationTitle(link.macName.isEmpty ? "LordMouse" : link.macName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if link.stage != .unpaired && link.stage != .denied {
                    ToolbarItem(placement: .topBarTrailing) { MoreMenu() }
                }
            }
        }
    }
}

struct MoreMenu: View {
    @EnvironmentObject var link: MacLink
    @State private var unpairing = false
    var body: some View {
        Menu {
            if link.demo {
                if link.stage == .ready { Button("Show a Lost Connection", systemImage: "wifi.exclamationmark") { link.loseDemo() } }
                Button("End the Demo", systemImage: "xmark") { link.endDemo() }
            } else { Button("Unpair This \(device)", systemImage: "minus.circle", role: .destructive) { unpairing = true } }
            Divider()
            AboutLinks()
        } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("More") }
        .confirmationDialog("Unpair this \(device)?", isPresented: $unpairing, titleVisibility: .visible) {
            Button("Unpair", role: .destructive) { link.unpair() }
        } message: { Text("To use it again, scan the code on your Mac again.") }
    }
}

struct AboutLinks: View {
    var body: some View {
        Link(destination: site.appending(path: "privacy")) { Label("Privacy", systemImage: "hand.raised") }
        Link(destination: URL(string: "https://github.com/ImmersiveMobileDesigns/lordmouse/blob/main/relay/README.md")!) { Label("How It Works", systemImage: "lock") }
        Link(destination: URL(string: "https://github.com/ImmersiveMobileDesigns/lordmouse/issues")!) { Label("Get Help", systemImage: "questionmark.circle") }
    }
}

// MARK: shared pieces

extension ShapeStyle where Self == Color {
    /// Softer than the main text, but strong enough to read. The system's own grey falls short of 4.5 to 1.
    static var quiet: Color { .primary.opacity(0.7) }
}
extension View {
    func card() -> some View {
        padding().frame(maxWidth: .infinity, alignment: .leading).background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
    }
    /// Keeps lines readable on an iPad or an unfolded iPhone.
    func column() -> some View { frame(maxWidth: 600).frame(maxWidth: .infinity) }
}

/// The main button: dark words on amber, which stay readable in light and dark.
struct MainButton<L: View>: View {
    @Environment(\.isEnabled) private var on
    let action: () -> Void
    @ViewBuilder let label: L
    var body: some View {
        Button(action: action) { label.fontWeight(.semibold).foregroundStyle(on ? AnyShapeStyle(.black) : AnyShapeStyle(.secondary)) }
            .buttonStyle(.borderedProminent).tint(Color("Amber"))
    }
}

/// The other buttons: dark amber words on a pale amber shape.
struct QuietButton<L: View>: View {
    let action: () -> Void
    @ViewBuilder let label: L
    var body: some View {
        Button(action: action) { label.foregroundStyle(Color("AmberInk")) }.buttonStyle(.bordered).tint(Color("Amber"))
    }
}

/// Side by side where it fits, one under the other with large text.
struct Row<C: View>: View {
    @ViewBuilder let content: C
    var body: some View {
        ViewThatFits(in: .horizontal) { HStack(spacing: 12) { content }; VStack(spacing: 12) { content } }
    }
}

/// Puts the examples on as many lines as they need, so none are hidden off the edge.
struct Flow: Layout {
    var gap: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let p = places(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? p.map(\.maxX).max() ?? 0, height: p.map(\.maxY).max() ?? 0)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, r) in zip(subviews, places(b.width, subviews)) { v.place(at: CGPoint(x: b.minX + r.minX, y: b.minY + r.minY), proposal: .init(r.size)) }
    }
    private func places(_ width: CGFloat, _ views: Subviews) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, tall: CGFloat = 0
        return views.map { v in
            let s = v.sizeThatFits(.init(width: width, height: nil))
            if x > 0, x + s.width > width { x = 0; y += tall + gap; tall = 0 }
            defer { x += s.width + gap; tall = max(tall, s.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: s)
        }
    }
}

/// The system Paste button reads the clipboard only when tapped, without asking.
struct PasteLink: View {
    @EnvironmentObject var link: MacLink
    let done: (Bool) -> Void
    var body: some View {
        PasteButton(payloadType: String.self) { got in Task { @MainActor in done(got.first.map { link.pair($0) } ?? false) } }
            .buttonBorderShape(.capsule).labelStyle(.titleAndIcon)
    }
}

// MARK: pairing

struct PairView: View {
    @EnvironmentObject var link: MacLink
    @State private var scanning = false
    @State private var problem: String?
    @ScaledMetric(relativeTo: .headline) private var dot = 26.0
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image("Mark").resizable().frame(width: 76, height: 76).clipShape(RoundedRectangle(cornerRadius: 17)).accessibilityHidden(true)
                Text("Control your Mac from your \(device)").font(.title2.bold()).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Text("Ask in plain words. Your Mac does it, and asks you here before anything risky.")
                    .foregroundStyle(.quiet).multilineTextAlignment(.center)

                if let p = problem ?? (link.stage == .denied ? "Your Mac said no. Scan the code again to ask again." : nil) {
                    Label { Text(p) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("With LordMouse on your Mac").font(.headline).accessibilityAddTraits(.isHeader)
                    step(1, "Open LordMouse Settings, then Connections.")
                    step(2, "Turn on “Control from your phone”.")
                    step(3, "Scan the code it shows.")
                    MainButton { scanning = true } label: { Label("Scan the Code", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity) }
                        .controlSize(.large)
                    Row {
                        Text("Or click Copy Link there, then").font(.subheadline).foregroundStyle(.quiet)
                        PasteLink { problem = $0 ? nil : "That isn’t a LordMouse pairing link." }
                    }
                    .frame(maxWidth: .infinity)
                }
                .card()

                VStack(alignment: .leading, spacing: 12) {
                    Text("No Mac at hand?").font(.headline).accessibilityAddTraits(.isHeader)
                    Text("Try it with a pretend Mac. Nothing leaves this \(device).").font(.subheadline).foregroundStyle(.quiet)
                    QuietButton { link.startDemo() } label: { Label("Try the Demo", systemImage: "play.circle").frame(maxWidth: .infinity) }
                        .controlSize(.large)
                }
                .card()

                Link("Get LordMouse for Mac, free", destination: site)
                Text("LordMouse is free and open source. Your \(device) and Mac talk through lordmouse.com, sealed so only they can read it. If you chose an online AI on your Mac, your Mac sends it what you ask.")
                    .font(.footnote).foregroundStyle(.quiet).multilineTextAlignment(.center)
                Row { AboutLinks().frame(minHeight: 44).contentShape(Rectangle()) }.font(.footnote).labelStyle(.titleOnly)
            }
            .padding(20).column()
        }
        .sheet(isPresented: $scanning) {
            ScannerSheet { scanning = false; problem = $0 }
        }
    }
    func step(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)").font(.headline).frame(width: dot, height: dot).background(Color("Amber"), in: Circle()).foregroundStyle(.black)
            Text(t)
        }
        .accessibilityElement(children: .combine)
    }
}

struct WaitView: View {
    @EnvironmentObject var link: MacLink
    let check: String
    @ScaledMetric(relativeTo: .largeTitle) private var digits = 44.0
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "desktopcomputer").font(.system(size: 56)).foregroundStyle(Color("Amber")).accessibilityHidden(true)
                Text("Check your Mac").font(.title2.bold()).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Text("LordMouse is asking whether this \(device) may control it. If your Mac shows this number, click Allow there.")
                    .multilineTextAlignment(.center).foregroundStyle(.quiet)
                Text(check).font(.system(size: digits, weight: .bold, design: .monospaced)).kerning(6).lineLimit(1).minimumScaleFactor(0.5)
                    .accessibilityLabel("Number: " + check.map(String.init).joined(separator: " "))
                if link.demo {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Demo: this is what your Mac asks").font(.caption).foregroundStyle(.quiet)
                        Text("Let “\(device)” control this Mac?").font(.headline)
                        Text("Only allow it if your phone shows \(check).").font(.subheadline)
                        Row {
                            QuietButton { link.endDemo() } label: { Text("Don’t Allow").frame(maxWidth: .infinity) }
                            MainButton { link.allowDemo() } label: { Text("Allow").frame(maxWidth: .infinity) }
                        }
                    }
                    .card()
                } else {
                    ProgressView()
                    Button("Cancel") { link.unpair() }
                }
            }
            .padding(24).padding(.top, 30).column()
        }
    }
}

// MARK: remote

struct RemoteView: View {
    @EnvironmentObject var link: MacLink
    @State private var request = ""
    @FocusState private var typing: Bool
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .headline) private var arrow = 30.0

    var body: some View {
        ScrollViewReader { page in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if link.demo {
                        Label("Demo: nothing happens on a real Mac.", systemImage: "play.circle").font(.subheadline)
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color("Amber").opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
                    }
                    if link.stage == .ready { if link.demo { DemoScreen(screen: link.demoScreen) } } else { connection }
                    asking
                    if let q = link.question { QuestionCard(q: q).id("question") }
                    if link.busy || !link.lines.isEmpty || !link.now.isEmpty { progress }
                    if !link.chips.isEmpty, !link.busy {
                        Text("Try").font(.subheadline).foregroundStyle(.quiet).accessibilityAddTraits(.isHeader)
                        Flow {
                            ForEach(link.chips, id: \.self) { c in
                                QuietButton { request = c; typing = false } label: { Text(c).lineLimit(4).multilineTextAlignment(.leading) }
                                    .buttonBorderShape(.roundedRectangle(radius: 18))
                            }
                        }
                    }
                    Label(link.demo ? "In the demo, nothing leaves this \(device)."
                                    : "End-to-end encrypted: only your Mac and this \(device) can read what you send. If you chose an online AI on your Mac, your Mac sends it what you ask.", systemImage: "lock.fill")
                        .font(.footnote).foregroundStyle(.quiet)
                }
                .padding(20).column()
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { link.refresh() }
            .onChange(of: link.question) { _, q in if q != nil { withAnimation { page.scrollTo("question", anchor: type.isAccessibilitySize ? .top : nil) } } }
        }
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if link.stage == .connecting { Label("Connecting…", systemImage: "antenna.radiowaves.left.and.right").font(.headline) }
            else {
                Label("Your Mac isn’t reachable", systemImage: "wifi.exclamationmark").font(.headline)
                Text("Make sure your Mac is awake and online, LordMouse is open, and “Control from your phone” is on. Check this \(device)’s connection too.").font(.subheadline).foregroundStyle(.quiet)
                QuietButton { link.tryAgain() } label: { Text("Try Again") }
            }
        }
        .card()
    }

    private var asking: some View {
        VStack(alignment: .leading, spacing: 8) {
            let large = type.isAccessibilitySize
            (large ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 10)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 10))) {
                TextField("What should your Mac do?", text: $request, prompt: Text(large ? "Ask your Mac" : "What should your Mac do?").foregroundStyle(.quiet), axis: .vertical)
                    .lineLimit(1...4).focused($typing).submitLabel(.send)
                    .onChange(of: request) { old, new in       // In a field that can grow, the Send key types a new line instead.
                        if new.count == old.count + 1, new.filter(\.isNewline).count > old.filter(\.isNewline).count { request = old; go() }
                    }
                    .padding(12).background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
                MainButton(action: go) { Image(systemName: "arrow.up").font(.headline).frame(width: arrow, height: arrow) }
                    .buttonBorderShape(.circle)
                    .disabled(request.trimmingCharacters(in: .whitespaces).isEmpty || MacLink.tooLong(request) || link.busy || link.stage != .ready)
                    .accessibilityLabel("Send").accessibilityIdentifier("send")
            }
            if MacLink.tooLong(request) { Text("That’s too long. Send it in shorter parts.").font(.footnote) }
            else if !link.busy { Text("Tip: tap the mic on your keyboard to speak.").font(.footnote).foregroundStyle(.quiet) }
        }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !link.app.isEmpty { Text("In " + link.app).font(.caption).foregroundStyle(.quiet) }
            if !link.now.isEmpty {
                HStack(spacing: 8) {
                    if link.busy { ProgressView().controlSize(.small).accessibilityLabel("Working") }
                    Text(link.now).font(.headline)
                }
            }
            ForEach(link.lines) { l in
                Label { Text(l.text) } icon: {
                    Image(systemName: l.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(l.ok ? .green : .orange)
                        .accessibilityLabel(l.ok ? "Done" : "Problem")
                }
            }
            if link.busy { QuietButton { link.stopMac() } label: { Label("Stop", systemImage: "stop.fill") }.padding(.top, 4) }
        }
        .card()
    }

    func go() {
        let r = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !r.isEmpty, !MacLink.tooLong(r), !link.busy, link.stage == .ready else { return }
        link.ask(r); request = ""; typing = false
    }
}

struct QuestionCard: View {
    @EnvironmentObject var link: MacLink
    let q: MacLink.Question
    @State private var all = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label { Text("LordMouse asks first") } icon: { Image(systemName: "hand.raised.fill").foregroundStyle(Color("Amber")) }.font(.subheadline.bold())
            Text(q.text + "?").font(.headline)
            if let d = q.detail {
                // Never cut off without saying so: this is what they're about to approve.
                VStack(alignment: .leading, spacing: 8) {
                    Text(d).font(.callout).lineLimit(all ? nil : 12).textSelection(.enabled)
                    if !all, d.count > 160 || d.filter(\.isNewline).count > 8 { Button("Show All") { all = true }.font(.callout) }
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: RoundedRectangle(cornerRadius: 10))
            }
            Row {
                QuietButton { link.answer(false) } label: { Text("Don’t Do It").frame(maxWidth: .infinity) }
                MainButton { link.answer(true) } label: { Text("Do It").frame(maxWidth: .infinity) }
            }
        }
        .card()
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color("Amber"), lineWidth: 1.5))
        .onChange(of: q) { all = false }
        .accessibilityElement(children: .contain)
    }
}
