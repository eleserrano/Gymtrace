import SwiftUI
import SwiftData

@main
struct GymTraceApp: App {
    let container: ModelContainer

    init() {
        container = SharedModel.container
        PhoneWatchBridge.shared.start(container: container) // conexión con el Apple Watch
        LiveWorkoutManager.shared.setup(container: container) // pantalla de bloqueo y avisos
        GymTraceShortcuts.updateAppShortcutParameters() // Siri conoce tus rutinas
        HomeWidgetData.update(container: container) // widget de inicio
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("accent") private var accent: AccentChoice = .rosa
    @AppStorage("appearance") private var appearance: AppearanceChoice = .claro

    var body: some View {
        TabView {
            StartView()
                .tabItem { Label("Entreno", systemImage: "dumbbell") }
            ProfileView()
                .tabItem { Label("Perfil", systemImage: "person.crop.circle") }
            SettingsView()
                .tabItem { Label("Ajustes", systemImage: "gearshape") }
        }
        .tint(accent.color)
        .preferredColorScheme(appearance.scheme)
        .task { Seed.insertIfNeeded(context) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                PhoneWatchBridge.shared.schedulePush()
                HomeWidgetData.update(container: SharedModel.container)
            }
        }
        .onChange(of: accent) { _, _ in PhoneWatchBridge.shared.schedulePush() }
    }
}
