import AppKit
import LordMouseCore
import SwiftUI

/// The colours of the icon: amber, with dark ink on top.
enum Brand {
    static let ink = Color(red: 0.13, green: 0.10, blue: 0.18)
    static let amber = Color(red: 0.96, green: 0.68, blue: 0.16)
    static let fill = LinearGradient(colors: [Color(red: 1, green: 0.84, blue: 0.42), amber], startPoint: .top, endPoint: .bottom)
}

/// The one button that goes on.
struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.body.weight(.semibold)).foregroundStyle(enabled ? AnyShapeStyle(Brand.ink) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 20).padding(.vertical, 7)
            .background(enabled ? AnyShapeStyle(Brand.fill) : AnyShapeStyle(.quaternary), in: RoundedRectangle(cornerRadius: 8))
            .brightness(c.isPressed ? -0.08 : 0).contentShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// A small coloured square with a symbol, at the start of a row.
struct Tile: View {
    let symbol: String, color: Color
    var body: some View {
        Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 32, height: 32).background(color.gradient, in: RoundedRectangle(cornerRadius: 8)).accessibilityHidden(true)
    }
}

/// The Setup window. Each step is in a file of its own: SetupTry, SetupPermissions, SetupAI and SetupVoice.
struct SetupView: View {
    @ObservedObject var m: Model
    @ObservedObject var s: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 60, height: 60).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "LordMouse").font(.system(size: 24, weight: .bold, design: .rounded))
                        Text("Tell your Mac what to do.").foregroundStyle(.secondary)
                    }
                }
                steps
            }
            .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 16)
            .background(LinearGradient(colors: [Brand.amber.opacity(0.22), Brand.amber.opacity(0.04)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            Divider()
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        switch s.step {
                        case .tryIt: tryIt
                        case .permissions: permissions
                        case .ai: ai
                        case .voice: voice
                        }
                    }
                    .padding(24).frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(s.step)      // each step starts at its top
                // The box for the picked AI opens below the list, and so do its results: bring them into view.
                .onChange(of: s.choice.provider) { showDetails(scroll) }
                .onChange(of: s.result) { showDetails(scroll) }
                // Opened again with an AI that sends requests: what is sent, and where, is said at the end of its box.
                .onChange(of: s.step, initial: true) { if s.choice.provider != .onDevice { showDetails(scroll) } }
                .background(ShowName(v: m.voiceSetup) { if s.step == .voice { show(Self.nameBox, scroll) } })
            }
            Divider()
            footer.padding(.horizontal, 24).padding(.vertical, 16)
        }
        .frame(width: 580, height: 660)
    }

    // MARK: steps

    var steps: some View {
        HStack(spacing: 4) {
            ForEach(SetupStep.allCases, id: \.self) { step in
                let on = s.step == step
                Button { s.step = step } label: {
                    HStack(spacing: 6) { Text(verbatim: "\(step.rawValue + 1)").opacity(0.6); Text(title(step)).lineLimit(1) }
                        .font(.callout.weight(on ? .semibold : .medium)).foregroundStyle(on ? Brand.ink : .primary)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(on ? AnyShapeStyle(Brand.fill) : AnyShapeStyle(.clear), in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3).background(.quaternary.opacity(0.5), in: Capsule())
    }
    func title(_ step: SetupStep) -> LocalizedStringKey {
        switch step { case .tryIt: "First try"; case .permissions: "Permissions"; case .ai: "AI"; case .voice: "Talking" }
    }

    /// Each step brings its own buttons.
    var footer: some View {
        HStack {
            if let back { Button("Back") { s.step = back } }
            Spacer()
            switch s.step {
            case .tryIt: tryButtons
            case .permissions: permissionsButtons
            case .ai: aiButtons
            case .voice: voiceButtons
            }
        }
        .frame(minHeight: 30)      // the same height with and without the large button
    }

    func heading(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    static let detailsBox = "details", nameBox = "name"
    private func showDetails(_ scroll: ScrollViewProxy) {
        guard s.step == .ai else { return }
        show(Self.detailsBox, scroll)
    }
    private func show(_ box: String, _ scroll: ScrollViewProxy) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {      // once it has been laid out
            withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .default) { scroll.scrollTo(box) }
        }
    }
}
