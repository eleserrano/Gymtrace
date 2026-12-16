import AppIntents
import SwiftData

// ============================================================
// Atajos de Siri: "Oye Siri, empieza Pierna en GymTrace"
// ============================================================

/// Una rutina, tal como la ven Siri y la app Atajos
struct RoutineEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Rutina"
    static let defaultQuery = RoutineQuery()

    let id: String
    let name: String
    let gymName: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(gymName)")
    }
}

struct RoutineQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [RoutineEntity] {
        Self.allRoutines().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [RoutineEntity] {
        Self.allRoutines()
    }

    @MainActor
    static func allRoutines() -> [RoutineEntity] {
        let workouts = (try? SharedModel.container.mainContext.fetch(FetchDescriptor<Workout>())) ?? []
        return workouts.filter(\.isTemplate)
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
            .map { RoutineEntity(id: PhoneWatchBridge.idString($0), name: $0.displayName,
                                 gymName: $0.gym?.name ?? "Sin gimnasio") }
    }
}

/// Empieza una rutina y abre la pantalla del entreno
struct StartRoutineIntent: AppIntent {
    static let title: LocalizedStringResource = "Empezar rutina"
    static let description = IntentDescription("Empieza una de tus rutinas de GymTrace.")
    static let openAppWhenRun = true

    @Parameter(title: "Rutina")
    var routine: RoutineEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = SharedModel.container.mainContext
        if SharedModel.activeWorkout() != nil {
            AppNavigation.shared.openActiveWorkout = true
            return .result(dialog: "Ya tienes un entreno en curso. Te lo abro.")
        }
        let workouts = (try? context.fetch(FetchDescriptor<Workout>())) ?? []
        guard let template = workouts.first(where: { $0.isTemplate && PhoneWatchBridge.idString($0) == routine.id }) else {
            return .result(dialog: "No encuentro esa rutina.")
        }
        let workout = WorkoutActions.start(from: template, context: context)
        try? context.save()
        LiveWorkoutManager.shared.sync(active: workout)
        AppNavigation.shared.openActiveWorkout = true
        return .result(dialog: "¡A por ello! Empezando \(routine.name).")
    }
}

/// Empieza un entreno vacío en el último gimnasio usado
struct StartEmptyWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Empezar entreno vacío"
    static let description = IntentDescription("Empieza un entreno vacío en GymTrace.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = SharedModel.container.mainContext
        if SharedModel.activeWorkout() == nil {
            let finished = ((try? context.fetch(FetchDescriptor<Workout>())) ?? [])
                .filter { !$0.isTemplate && $0.endedAt != nil }
                .sorted { $0.startedAt > $1.startedAt }
            let workout = WorkoutActions.start(gym: finished.first?.gym, context: context)
            try? context.save()
            LiveWorkoutManager.shared.sync(active: workout)
        }
        AppNavigation.shared.openActiveWorkout = true
        return .result(dialog: "¡Entreno empezado!")
    }
}

struct GymTraceShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartRoutineIntent(),
            phrases: [
                "Empieza \(\.$routine) en \(.applicationName)",
                "Empezar \(\.$routine) con \(.applicationName)",
                "Entrenar \(\.$routine) con \(.applicationName)"
            ],
            shortTitle: "Empezar rutina",
            systemImageName: "dumbbell.fill"
        )
        AppShortcut(
            intent: StartEmptyWorkoutIntent(),
            phrases: [
                "Empieza un entreno en \(.applicationName)",
                "Empezar entreno con \(.applicationName)"
            ],
            shortTitle: "Entreno vacío",
            systemImageName: "plus.circle"
        )
    }
}
