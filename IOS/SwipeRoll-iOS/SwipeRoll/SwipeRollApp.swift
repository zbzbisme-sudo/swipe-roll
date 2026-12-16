import SwiftUI

@main
struct SwipeRollApp: App {
    @StateObject private var store = SwipePhotoStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .inactive || newPhase == .background {
                store.flushProcessedIds()
            }
        }
    }
}
