import SwiftUI

@main
struct GymTraceWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        WatchStore.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(WatchStore.shared)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { WatchStore.shared.refresh() }
        }
    }
}
