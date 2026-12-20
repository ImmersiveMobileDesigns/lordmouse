import AppKit
import LordMouseCore
import SwiftUI

/// Setup, step 2: the one permission LordMouse can't press buttons without, then a real press to show it works.
extension SetupView {
    var permissions: some View { PermissionsStep(setup: self, m: m, c: m.check) }
    var permissionsButtons: some View { PermissionsButtons(setup: self, m: m, c: m.check) }

    /// The only way on from this step.
    func goOnFromPermissions() {
        m.stopWaiting()
        s.go(to: afterPermissions)      // past the AI step when there's nothing to decide
    }
}

private struct PermissionsStep: View {
    let setup: SetupView
    @ObservedObject var m: Model
    @ObservedObject var c: PressCheck

    var body: some View {
        VStack(alignment: .leading, spacing: 18) { if m.canControl { proof } else { ask } }
    }

    // MARK: asking macOS

    @ViewBuilder private var ask: some View {
        if c.choosesApps {
            setup.heading("Pick the apps it can use", "You choose each app. Start with Calculator and add more any time. LordMouse never reads password fields.")
        } else {
            setup.heading("Let LordMouse use your apps", "macOS asks you to allow this once. LordMouse reads button names and presses the one you ask for. It never reads password fields.")
        }
        setup.moveFirst
        VStack(alignment: .leading, spacing: 10) {
            if c.choosesApps {
                step(1, "Click **+** and choose **LordMouse**.")
                step(2, "Click **Choose Apps** and pick **Calculator**, plus any app you want help with.")
                step(3, "Use Touch ID or your Mac password.")
            } else {
                step(1, "Turn on **LordMouse** in the list.")
                step(2, "Use Touch ID or your Mac password.")
            }
        }
        if c.choosesApps {
            Text("macOS will warn you about full control. You don’t need **Override System Protections**.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        waiting
        if c.late {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text("Can’t find LordMouse? Click **+** and choose it from Applications.").fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }.fixedSize()
                }
                // An entry from an older copy looks turned on and does nothing.
                Text("Already there, but nothing happens? Select LordMouse, click **−** to remove it, then add it again with **+**.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func step(_ n: Int, _ words: LocalizedStringKey) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: "\(n)").font(.callout.weight(.bold)).foregroundStyle(Brand.ink).frame(width: 22, height: 22).background(Brand.fill, in: Circle())
            Text(words).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var waiting: some View {
        if c.wait != nil {
            Label("Waiting for macOS. This window stays here and moves on by itself.", systemImage: "hourglass").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: the real press

    @ViewBuilder private var proof: some View {
        setup.heading("Now watch it press a button", "LordMouse will press 7 in Calculator. Your pointer won’t move.")
        HStack(spacing: 10) {
            Text("press 7").font(.title3)
            Spacer(minLength: 0)
            if c.pressing { ProgressView().controlSize(.small) }
            tryButton
        }
        .frame(minHeight: 30)
        .padding(.leading, 12).padding(8).background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Brand.amber, lineWidth: 1.5))
        if c.pressing { Text("Pressing 7 in Calculator…").foregroundStyle(.secondary) }
        if c.result == .worked {
            Label { Text("Pressed 7 in Calculator.") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }.font(.headline.weight(.medium))
            if c.choosesApps { Text("LordMouse can control the apps you picked. Add more in System Settings > Privacy & Security > System & App Protection Override.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        } else if let r = c.result { PressProblem(result: r, m: m) { m.goToSystemSettings($0) } }
        waiting
    }

    /// The button people should press: this one until it worked, then Continue.
    @ViewBuilder private var tryButton: some View {
        let go = { _ = Task { await m.pressSeven(from: m.setup) } }
        if c.result == .worked { Button("Try It", action: go) }
        else { Button(c.result == nil ? "Try It" : "Try Again", action: go).buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction).disabled(c.pressing) }
    }
}

/// Going on is always possible, whatever macOS or Calculator says.
private struct PermissionsButtons: View {
    let setup: SetupView
    @ObservedObject var m: Model
    @ObservedObject var c: PressCheck
    var body: some View {
        if !m.canControl {
            Button("Not Now") { setup.goOnFromPermissions() }.help("LordMouse can open apps, folders and websites for now. To press buttons, choose Finish Setup in its menu.")
            Button("Open System Settings") { m.goToSystemSettings() }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
        } else if c.result == .worked {
            Button("Continue") { setup.goOnFromPermissions() }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
        } else {
            Button("Continue") { setup.goOnFromPermissions() }
        }
    }
}

/// Why "press 7" didn't work, and what to do about it. Trying again is a button beside it, in Setup and in Settings.
struct PressProblem: View {
    let result: PressTest.Result
    let m: Model
    let openSettings: (PermissionWait.Need) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                title.font(.headline)
                detail.foregroundStyle(.secondary)
                button.padding(.top, 2)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
    private var title: Text {
        switch result {
        case .worked: Text(verbatim: "")
        case .notPicked: Text("LordMouse can’t use Calculator yet.")
        case .broken, .notAllowed: Text("macOS says yes, but the press didn’t work.")      // not allowed after all: refresh() clears that at once
        case .unchanged: Text("LordMouse pressed 7, but Calculator didn’t change.")
        case .noButton: Text("Calculator isn’t showing its number buttons.")
        case .wouldntOpen: Text("Calculator didn’t open.")
        case .refused: Text("Your own settings keep LordMouse out of Calculator.")
        }
    }
    private var detail: Text {
        switch result {
        case .worked: Text(verbatim: "")
        case .notPicked: Text("In System Settings, click **ⓘ** beside LordMouse and add **Calculator**. If that doesn’t work, remove LordMouse with **−**, then add it again with **+** and pick **Calculator**.")
        case .broken, .notAllowed: Text("macOS may be remembering an older copy of LordMouse. In System Settings, select LordMouse, click **−** to remove it, then add it again with **+**.")
        case .unchanged: Text("Clear Calculator, then try again.")
        case .noButton: Text("In Calculator’s View menu, choose Basic, then try again.")
        case .wouldntOpen: Text("Open it yourself, then try again.")
        case .refused(let why): Text(verbatim: why)
        }
    }
    @ViewBuilder private var button: some View {
        switch result {
        case .notPicked: Button("Open System Settings") { openSettings(.calculator) }
        case .broken, .notAllowed: Button("Open System Settings") { openSettings(.again) }
        case .refused: Button("Open LordMouse Settings") { m.showSettings(tab: 3) }
        default: EmptyView()
        }
    }
}

/// The same check in Settings, for when the permission breaks later. It says nothing it hasn't tried.
struct PressRow: View {
    @ObservedObject var m: Model
    @ObservedObject var c: PressCheck

    var body: some View {
        HStack(spacing: 12) {
            if let r = c.result, r != .worked, m.canControl {
                PressProblem(result: r, m: m) { _ in m.askAccessibility() }      // Setup isn't open, so nothing waits
            } else {
                Image(systemName: icon.0).foregroundStyle(icon.1).accessibilityHidden(true)
                Text(words).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if c.pressing { ProgressView().controlSize(.small) }
            if m.canControl { Button(c.result == nil ? "Check Now" : c.result == .worked ? "Check Again" : "Try Again") { m.checkFromSettings() }.disabled(c.pressing).fixedSize() }
            else { Button(Model.finishSetup) { m.showSetup(.permissions); m.guide.step = .permissions }.fixedSize() }
        }
    }
    private var icon: (String, Color) {
        !m.canControl ? ("exclamationmark.triangle.fill", .orange) : c.result == .worked ? ("checkmark.circle.fill", .green) : ("hand.point.up.left", .secondary)
    }
    private var words: LocalizedStringKey {
        if !m.canControl { return "LordMouse can’t press buttons yet, because macOS hasn’t allowed it." }
        if c.pressing { return "Pressing 7 in Calculator…" }
        if c.result == .worked { return "LordMouse can press buttons: it just pressed 7 in Calculator." }
        return "macOS says LordMouse may press buttons. To be sure, this check presses 7 in Calculator."
    }
}
