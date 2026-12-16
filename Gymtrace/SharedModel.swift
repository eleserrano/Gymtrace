import Foundation
import Observation
import SwiftData

/// Base de datos única de la app (la usan la app, Siri y los avisos)
enum SharedModel {
    @MainActor static let container: ModelContainer = {
        do {
            return try ModelContainer(for: Gym.self, Exercise.self, Workout.self, WorkoutExercise.self,
                                      SetEntry.self, UserProfile.self, ExerciseNote.self)
        } catch {
            fatalError("No se pudo abrir la base de datos: \(error)")
        }
    }()

    @MainActor static func activeWorkout() -> Workout? {
        let workouts = (try? container.mainContext.fetch(FetchDescriptor<Workout>())) ?? []
        return workouts.first { !$0.isTemplate && $0.endedAt == nil }
    }
}

/// Peticiones de navegación que llegan desde fuera (Siri, avisos)
@MainActor
@Observable
final class AppNavigation {
    static let shared = AppNavigation()
    /// Abre la pantalla del entreno en curso
    var openActiveWorkout = false
}
