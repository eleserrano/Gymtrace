import Foundation
import SwiftData

@Model
final class Gym {
    var name: String
    var createdAt: Date

    /// Entrenos y rutinas de este gimnasio
    @Relationship(deleteRule: .nullify, inverse: \Workout.gym)
    var workouts: [Workout] = []

    /// Ejercicios disponibles en este gimnasio (relación muchos-a-muchos con Exercise.gyms)
    var exercises: [Exercise] = []

    /// Notas de ejercicios en este gimnasio
    @Relationship(deleteRule: .cascade, inverse: \ExerciseNote.gym)
    var notes: [ExerciseNote] = []

    init(name: String) {
        self.name = name
        self.createdAt = .now
    }
}

@Model
final class Exercise {
    var name: String
    var muscle: String
    var createdAt: Date

    /// Si está vacío, el ejercicio está disponible en todos los gimnasios.
    @Relationship(inverse: \Gym.exercises)
    var gyms: [Gym] = []

    @Relationship(deleteRule: .nullify, inverse: \WorkoutExercise.exercise)
    var usages: [WorkoutExercise] = []

    /// Notas de este ejercicio (una por gimnasio)
    @Relationship(deleteRule: .cascade, inverse: \ExerciseNote.exercise)
    var noteEntries: [ExerciseNote] = []

    init(name: String, muscle: String) {
        self.name = name
        self.muscle = muscle
        self.createdAt = .now
    }

    func isAvailable(in gym: Gym?) -> Bool {
        guard let gym else { return true }
        return gyms.isEmpty || gyms.contains { $0 === gym }
    }
}

/// Un entreno real (con fecha y duración) o una rutina guardada (isTemplate = true).
@Model
final class Workout {
    var name: String = ""
    var isTemplate: Bool = false
    var startedAt: Date
    var endedAt: Date?
    var gym: Gym?

    @Relationship(deleteRule: .cascade, inverse: \WorkoutExercise.workout)
    var entries: [WorkoutExercise] = []

    init(name: String = "", isTemplate: Bool = false, startedAt: Date = .now) {
        self.name = name
        self.isTemplate = isTemplate
        self.startedAt = startedAt
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { return trimmed }
        return isTemplate ? "Rutina sin nombre" : "Entreno"
    }

    var sortedEntries: [WorkoutExercise] { entries.sorted { $0.order < $1.order } }
    var completedSets: [SetEntry] { entries.flatMap(\.sets).filter(\.done) }
    var volume: Double { completedSets.reduce(0) { $0 + $1.weight * Double($1.reps) } }
    var duration: TimeInterval { (endedAt ?? .now).timeIntervalSince(startedAt) }
}

@Model
final class WorkoutExercise {
    var order: Int
    var exercise: Exercise?
    var workout: Workout?
    /// 0 = sin superserie; los ejercicios con el mismo número van juntos
    var supersetGroup: Int = 0

    @Relationship(deleteRule: .cascade, inverse: \SetEntry.entry)
    var sets: [SetEntry] = []

    init(order: Int) {
        self.order = order
    }

    var sortedSets: [SetEntry] { sets.sorted { $0.order < $1.order } }
}

@Model
final class SetEntry {
    var order: Int
    var weight: Double
    var reps: Int
    var done: Bool
    var entry: WorkoutExercise?

    init(order: Int, weight: Double = 0, reps: Int = 0) {
        self.order = order
        self.weight = weight
        self.reps = reps
        self.done = false
    }
}

/// Perfil personal (solo hay uno)
@Model
final class UserProfile {
    var name: String = ""
    var bodyWeight: Double = 0   // kg, 0 = sin indicar
    var height: Double = 0       // cm, 0 = sin indicar
    @Attribute(.externalStorage) var photo: Data?
    var createdAt: Date

    init() {
        self.createdAt = .now
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Mi perfil" : trimmed
    }

    var initials: String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
}

/// Nota de un ejercicio en un gimnasio concreto (p. ej. "asiento en el 4")
@Model
final class ExerciseNote {
    var text: String = ""
    var exercise: Exercise?
    var gym: Gym?

    init(text: String) {
        self.text = text
    }
}
