import AppKit
import LordMouseCore
import SwiftUI

/// Setup, step 1: something works before anything is asked. Opening an app needs no permission, AI, account or internet.
extension SetupView {
    @ViewBuilder var tryIt: some View {
        heading("Try it now", "Type what you want and LordMouse does it. This one only opens Calculator.")
        moveFirst
        HStack(spacing: 10) {
            TextField("What to try", text: $s.request).labelsHidden().textFieldStyle(.plain).font(.title3).onSubmit { go() }
            if s.trying { ProgressView().controlSize(.small) }
            tryButton
        }
        .frame(minHeight: 30)
        .padding(.leading, 12).padding(8).background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Brand.amber, lineWidth: 1.5))
        if let t = s.tried {
            Label { Text(verbatim: t.words).fixedSize(horizontal: false, vertical: true) } icon: {
                Image(systemName: t.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(t.ok ? .green : .orange)
            }.font(.headline.weight(.medium))
        }
        Text("Free, with no account. Nothing you type here goes to an AI.").foregroundStyle(.secondary)
    }

    /// The button people should press: Try It until something worked, then Continue.
    @ViewBuilder private var tryButton: some View {
        let empty = s.request.trimmingCharacters(in: .whitespaces).isEmpty
        if s.tried?.ok == true { Button("Try It") { go() }.disabled(s.trying || empty) }
        else { Button("Try It") { go() }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction).disabled(s.trying || empty) }
    }

    @ViewBuilder var tryButtons: some View {
        Button("Set Up Later") { m.closeSetup(later: true) }.help("Setup stays in the LordMouse menu, at the top of the screen.")
        if s.tried?.ok == true { Button("Continue") { s.go(to: .permissions) }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction) }
        else { Button("Continue") { s.go(to: .permissions) } }
    }

    private func go() {
        Task {
            guard await s.tryIt() else { return }
            // Long enough to see it open and read the tick. What opened is in front now, so Setup comes back by itself.
            try? await Task.sleep(for: .milliseconds(1600))
            guard s.step == .tryIt, s.tried?.ok == true else { return }
            s.step = .permissions; m.bringSetupBack()
        }
    }

    /// macOS ties permissions to where the app is, so moving it comes before everything else.
    @ViewBuilder var moveFirst: some View { if m.outsideApplications { MoveLine(mover: .shared) } }
}
