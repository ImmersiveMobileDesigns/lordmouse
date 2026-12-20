import SwiftUI

@main struct LordMouseRemote: App {
    @StateObject private var link = MacLink()
    @Environment(\.scenePhase) private var scene

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(link)
                .tint(Color("AmberInk"))
                // A pairing link opened from the Camera or another app.
                .onOpenURL { url in link.pair(url.absoluteString) }
                .onChange(of: scene) { _, s in
                    if s == .active { link.refresh() } else if s == .background { link.disconnect() }
                }
        }
    }
}
