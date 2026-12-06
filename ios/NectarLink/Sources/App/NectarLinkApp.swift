// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

@main
struct NectarLinkApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var pairingOpen = false
    @State private var pendingLink: String?

    var body: some Scene {
        WindowGroup {
            ContentView(pairingOpen: $pairingOpen, pendingLink: $pendingLink)
                .environmentObject(model)
                // O QR do PC lido pela câmera do iPhone abre `nectarlink://pair?...` aqui.
                .onOpenURL { url in
                    guard url.scheme == "nectarlink", url.host == "pair" else { return }
                    pendingLink = url.absoluteString
                    pairingOpen = true
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.becameActive()
            }
        }
    }
}
