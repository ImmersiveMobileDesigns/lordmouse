import AppKit
import LordMouseCore
import UserNotifications

/// Phones that ask to be let in. The question comes up once the Mac is unlocked and LordMouse is free, one phone at a time,
/// and after a few refusals not again until the person looks at their phones in Settings.
@MainActor final class PhoneDoor {
    private unowned let m: Model
    private var line = PhoneLine(), asking: Relay.Phone?, trying: Task<Void, Never>?
    init(_ m: Model) { self.m = m }

    func knock(_ p: Relay.Phone) {
        line.add(p); m.phoneWaits = p.name
        if trying == nil { trying = Task { await ask(); trying = nil; m.phoneWaits = nil } }
    }

    private func ask() async {
        while line.first != nil {
            for p in line.tired() { refuse(p) }
            m.phoneWaits = line.first?.name
            guard !Model.locked, NSApp.modalWindow == nil, !m.typed, m.mayStart(.background) else { try? await Task.sleep(for: .seconds(1)); continue }
            guard let p = line.next() else { return }
            asking = p
            let yes = await m.askToLetIn(p)
            guard asking != nil else { continue }      // withdrawn: the code it scanned is gone
            asking = nil
            if !yes { refuse(p) }
            else if !m.relay.approve(p) { Model.notify("phone", String(localized: "The phone wasn’t added. Scan the code again.")) }
        }
    }
    private func refuse(_ p: Relay.Phone) {
        // Said once. Somebody may be asking again and again with a photo of the code.
        if m.relay.deny(p) { Model.notify("phone", String(localized: "Phones keep asking to control this Mac, so LordMouse stopped asking you. If it was you, open Settings > Connections and scan the code again. If not, make a new code there.")) }
    }

    /// The phones that asked are gone with the old code, or with phone control.
    func withdraw() {
        line.clear()
        if asking != nil { asking = nil; m.answer(false) }
    }
    /// The person looks at the phones in Settings: new ones may ask again, and a code that couldn't be read is tried again.
    func looked() { m.relay.askAgain(); m.relay.readAgain() }
}

extension Model {
    /// A word from LordMouse when no window of its own may be open.
    static func notify(_ id: String, _ words: String) {
        guard !Unseen.on, Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
        let n = UNMutableNotificationContent(); n.title = "LordMouse"; n.body = words
        Task { try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: n, trigger: nil)) }
    }
}
