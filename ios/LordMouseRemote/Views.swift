import SwiftUI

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
            if link.demo { Button("End the Demo", systemImage: "xmark") { link.endDemo() } }
            else { Button("Unpair This Phone", systemImage: "iphone.slash", role: .destructive) { unpairing = true } }
            Link(destination: URL(string: "https://lordmouse.com/privacy")!) { Label("Privacy", systemImage: "hand.raised") }
            Link(destination: URL(string: "https://github.com/ImmersiveMobileDesigns/lordmouse/blob/main/relay/README.md")!) { Label("How It Works", systemImage: "lock") }
        } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("More") }
        .confirmationDialog("Unpair this phone?", isPresented: $unpairing, titleVisibility: .visible) {
            Button("Unpair", role: .destructive) { link.unpair() }
        } message: { Text("To use it again, scan the code on your Mac again.") }
    }
}

// MARK: pairing

struct PairView: View {
    @EnvironmentObject var link: MacLink
    @State private var scanning = false
    @State private var problem: String?
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Image("Mark").resizable().frame(width: 96, height: 96).clipShape(RoundedRectangle(cornerRadius: 22)).accessibilityHidden(true)
                    .padding(.top, 30)
                Text("Control your Mac from your phone").font(.title2.bold()).multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 12) {
                    step(1, "On your Mac, open LordMouse Settings, then Connections.")
                    step(2, "Turn on “Control from your phone”.")
                    step(3, "Scan the code it shows.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding().background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
                if link.stage == .denied {
                    Label("Your Mac said no. Scan the code again to ask again.", systemImage: "xmark.circle").foregroundStyle(.secondary)
                }
                if let problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                Button { scanning = true } label: { Label("Scan the Code", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                HStack(spacing: 10) {
                    Text("Or copy the link on your Mac and").font(.subheadline).foregroundStyle(.secondary)
                    // The system Paste button reads the clipboard only when tapped, without asking.
                    PasteButton(payloadType: String.self) { got in
                        Task { @MainActor in
                            if let s = got.first, link.pair(s) { problem = nil } else { problem = "That isn’t a LordMouse pairing link." }
                        }
                    }
                    .buttonBorderShape(.capsule).labelStyle(.titleAndIcon)
                }
                Divider().padding(.vertical, 4)
                VStack(spacing: 6) {
                    Text("Don’t have LordMouse on a Mac yet?").font(.subheadline).foregroundStyle(.secondary)
                    Button("Try the Demo") { link.startDemo() }
                    Link("Get LordMouse for Mac, free", destination: URL(string: "https://lordmouse.com")!).font(.subheadline)
                }
                Text("LordMouse is free and open source. Your phone and Mac talk through lordmouse.com, sealed so only they can read it.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 8)
            }
            .padding(24)
        }
        .sheet(isPresented: $scanning) {
            ScannerSheet { code in
                scanning = false
                if !link.pair(code) { problem = "That code isn’t from LordMouse. Scan the one in LordMouse Settings > Connections." }
                else { problem = nil }
            }
        }
    }
    func step(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)").font(.headline).frame(width: 26, height: 26).background(Color("Amber"), in: Circle()).foregroundStyle(.black)
            Text(t)
        }
    }
}

struct WaitView: View {
    let check: String
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "desktopcomputer").font(.system(size: 56)).foregroundStyle(Color("Amber"))
            Text("Check your Mac").font(.title2.bold())
            Text("LordMouse is asking whether this phone may control it. If your Mac shows this number, click Allow there.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Text(check).font(.system(size: 44, weight: .bold, design: .monospaced)).kerning(6)
                .accessibilityLabel("Number: " + check.map(String.init).joined(separator: " "))
            ProgressView()
            Spacer(); Spacer()
        }
        .padding(28)
    }
}

// MARK: remote

struct RemoteView: View {
    @EnvironmentObject var link: MacLink
    @State private var request = ""
    @FocusState private var typing: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if link.demo {
                    Label("Demo: nothing happens on a real Mac.", systemImage: "play.circle").font(.subheadline)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color("Amber").opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
                }
                if link.stage == .offline || link.stage == .connecting {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(link.stage == .connecting ? "Connecting…" : "Your Mac isn’t reachable", systemImage: link.stage == .connecting ? "antenna.radiowaves.left.and.right" : "wifi.exclamationmark").font(.headline)
                        if link.stage == .offline {
                            Text("Make sure it’s awake, LordMouse is open, and “Control from your phone” is on.").font(.subheadline).foregroundStyle(.secondary)
                            Button("Try Again") { link.connect() }
                        }
                    }
                    .padding().frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
                }
                HStack(alignment: .bottom, spacing: 10) {
                    TextField("What should happen on your Mac?", text: $request, axis: .vertical)
                        .lineLimit(1...4).focused($typing).submitLabel(.send)
                        .onSubmit(go)
                        .padding(12).background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
                    Button(action: go) { Image(systemName: "arrow.up").font(.headline).frame(width: 30, height: 30) }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.circle)
                        .disabled(request.trimmingCharacters(in: .whitespaces).isEmpty || link.busy || link.stage != .ready)
                        .accessibilityLabel("Go")
                }
                Text("Tip: tap the mic on your keyboard to speak.").font(.footnote).foregroundStyle(.secondary)

                if let q = link.question { QuestionCard(q: q) }

                if link.busy || !link.lines.isEmpty || !link.now.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        if !link.app.isEmpty { Text("In " + link.app).font(.caption).foregroundStyle(.secondary) }
                        if !link.now.isEmpty {
                            HStack(spacing: 8) {
                                if link.busy { ProgressView().controlSize(.small) }
                                Text(link.now).font(.headline)
                            }
                        }
                        ForEach(link.lines) { l in
                            Label(l.text, systemImage: l.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(l.ok ? Color.primary : Color.orange)
                                .symbolRenderingMode(.multicolor)
                        }
                        if link.busy { Button("Stop", role: .destructive) { link.stopMac() }.buttonStyle(.bordered).padding(.top, 4) }
                    }
                    .padding().frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
                }

                if !link.chips.isEmpty {
                    Text("Try").font(.caption).foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(link.chips, id: \.self) { c in
                                Button(c) { request = c; typing = true }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                            }
                        }
                    }
                }
                Label("End-to-end encrypted: only your Mac and this phone can read what you send.", systemImage: "lock.fill")
                    .font(.footnote).foregroundStyle(.secondary).padding(.top, 8)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { link.refresh() }
    }

    func go() {
        let r = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !r.isEmpty, !link.busy, link.stage == .ready else { return }
        link.ask(r); request = ""; typing = false
    }
}

struct QuestionCard: View {
    @EnvironmentObject var link: MacLink
    let q: MacLink.Question
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("LordMouse asks first", systemImage: "hand.raised.fill").font(.caption.bold()).foregroundStyle(Color("Amber"))
            Text(q.text).font(.headline)
            if let d = q.detail {
                ScrollView { Text(d).font(.system(.callout, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                    .frame(maxHeight: 200).padding(10).background(.background, in: RoundedRectangle(cornerRadius: 10))
            }
            HStack {
                Button("Don’t Do It") { link.answer(false) }.buttonStyle(.bordered)
                Spacer()
                Button("Do It") { link.answer(true) }.buttonStyle(.borderedProminent)
            }
        }
        .padding().frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color("Amber"), lineWidth: 1.5))
    }
}
