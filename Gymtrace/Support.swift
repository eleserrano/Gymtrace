import SwiftUI
import SwiftData
import UIKit

// MARK: - Estilo

enum Theme {
    static let done = Color.green
}

/// Color de acento que elige el usuario en Biblioteca → Apariencia
enum AccentChoice: String, CaseIterable, Identifiable {
    case rosa, azul, morado, naranja, verde, rojo

    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    var color: Color {
        switch self {
        case .rosa: return Color(red: 1.00, green: 0.30, blue: 0.58)
        case .azul: return Color(red: 0.16, green: 0.47, blue: 1.00)
        case .morado: return Color(red: 0.55, green: 0.36, blue: 0.96)
        case .naranja: return Color(red: 1.00, green: 0.55, blue: 0.15)
        case .verde: return Color(red: 0.13, green: 0.72, blue: 0.45)
        case .rojo: return Color(red: 0.94, green: 0.27, blue: 0.27)
        }
    }
}

/// Fondo claro, oscuro o según el iPhone
enum AppearanceChoice: String, CaseIterable, Identifiable {
    case sistema, claro, oscuro

    var id: String { rawValue }

    var name: String {
        switch self {
        case .sistema: return "Automático"
        case .claro: return "Claro"
        case .oscuro: return "Oscuro"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .sistema: return nil
        case .claro: return .light
        case .oscuro: return .dark
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(.tint, in: RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.tint)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(TintShapeStyle().opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

func dismissKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

// MARK: - Formato

enum Fmt {
    static let spanish = Locale(identifier: "es_ES")

    /// Semanas de lunes a domingo
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        c.locale = spanish
        c.timeZone = .current
        return c
    }

    static func weight(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }

    /// 1:05:09 o 4:32
    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded(.up)))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// "1 h 5 min" o "45 min"
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds) / 60
        let h = minutes / 60
        return h > 0 ? "\(h) h \(minutes % 60) min" : "\(minutes) min"
    }

    /// "Jueves, 23 de octubre de 2026 · 18:05"
    static func dateTime(_ date: Date) -> String {
        let day = date.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(spanish))
        let time = date.formatted(.dateTime.hour().minute().locale(spanish))
        return capitalized(day) + " · " + time
    }

    /// "23 oct 2026"
    static func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year().locale(spanish))
    }

    /// Nombre por defecto según la hora: "Entreno de mañana / tarde / noche"
    static func defaultWorkoutName(_ date: Date) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 6..<14: return "Entreno de mañana"
        case 14..<21: return "Entreno de tarde"
        default: return "Entreno de noche"
        }
    }

    private static func capitalized(_ s: String) -> String {
        s.prefix(1).uppercased() + s.dropFirst()
    }
}

enum Muscles {
    static let all = ["Pecho", "Espalda", "Hombros", "Bíceps", "Tríceps", "Cuádriceps",
                      "Isquiotibiales", "Glúteos", "Gemelos", "Core", "Cardio", "Otro"]

    /// Ejercicios agrupados en tren superior / tren inferior / core y cardio,
    /// y dentro de cada grupo ordenados por músculo y nombre
    static func byZone(_ exercises: [Exercise]) -> [(zone: BodyZone, exercises: [Exercise])] {
        BodyZone.allCases.compactMap { zone in
            let list = exercises
                .filter { BodyZone.of($0.muscle) == zone }
                .sorted {
                    let a = all.firstIndex(of: $0.muscle) ?? all.count
                    let b = all.firstIndex(of: $1.muscle) ?? all.count
                    return a != b ? a < b : $0.name.localizedStandardCompare($1.name) == .orderedAscending
                }
            return list.isEmpty ? nil : (zone, list)
        }
    }
}

/// Zonas del cuerpo para agrupar ejercicios
enum BodyZone: String, CaseIterable, Identifiable, Hashable {
    case superior = "Tren superior"
    case inferior = "Tren inferior"
    case core = "Core y cardio"

    var id: Self { self }

    var muscles: [String] {
        switch self {
        case .superior: return ["Pecho", "Espalda", "Hombros", "Bíceps", "Tríceps"]
        case .inferior: return ["Cuádriceps", "Isquiotibiales", "Glúteos", "Gemelos"]
        case .core: return ["Core", "Cardio", "Otro"]
        }
    }

    var icon: String {
        switch self {
        case .superior: return "figure.strengthtraining.traditional"
        case .inferior: return "figure.step.training"
        case .core: return "figure.core.training"
        }
    }

    static func of(_ muscle: String) -> BodyZone {
        allCases.first { $0.muscles.contains(muscle) } ?? .core
    }
}

// MARK: - Lógica de entrenos y rutinas

enum WorkoutActions {
    /// Entreno vacío (arranca el cronómetro)
    static func start(gym: Gym?, name: String? = nil, context: ModelContext) -> Workout {
        let workout = Workout(name: name ?? Fmt.defaultWorkoutName(.now))
        context.insert(workout)
        workout.gym = gym
        return workout
    }

    /// Entreno a partir de una rutina: copia ejercicios, series, pesos y repeticiones.
    static func start(from routine: Workout, context: ModelContext) -> Workout {
        let workout = start(gym: routine.gym, name: routine.displayName, context: context)
        copyExercises(from: routine, to: workout, context: context)
        return workout
    }

    /// Rutina nueva vacía (sin cronómetro)
    static func newRoutine(gym: Gym?, context: ModelContext) -> Workout {
        let routine = Workout(isTemplate: true)
        context.insert(routine)
        routine.gym = gym
        return routine
    }

    /// Convierte un entreno terminado en rutina.
    @discardableResult
    static func saveAsRoutine(_ workout: Workout, context: ModelContext) -> Workout {
        let routine = newRoutine(gym: workout.gym, context: context)
        routine.name = workout.displayName
        copyExercises(from: workout, to: routine, context: context)
        try? context.save()
        return routine
    }

    static func copyExercises(from source: Workout, to target: Workout, context: ModelContext) {
        for (i, old) in source.sortedEntries.enumerated() {
            guard let exercise = old.exercise else { continue }
            let entry = WorkoutExercise(order: i)
            context.insert(entry)
            entry.exercise = exercise
            entry.supersetGroup = old.supersetGroup
            target.entries.append(entry)

            let oldSets = old.sortedSets
            for j in 0..<max(oldSets.count, 1) {
                let source = j < oldSets.count ? oldSets[j] : nil
                let set = SetEntry(order: j, weight: source?.weight ?? 0, reps: source?.reps ?? 0)
                context.insert(set)
                entry.sets.append(set)
            }
        }
    }

    static func add(_ exercises: [Exercise], to workout: Workout, context: ModelContext) {
        var next = (workout.entries.map(\.order).max() ?? -1) + 1
        for exercise in exercises {
            let entry = WorkoutExercise(order: next)
            context.insert(entry)
            entry.exercise = exercise
            workout.entries.append(entry)

            // Tantas series como la última vez en este gimnasio (mínimo 1)
            let previous = previousSets(for: exercise, gym: workout.gym, excluding: workout)
            for i in 0..<max(previous.count, 1) {
                let set = SetEntry(order: i)
                context.insert(set)
                entry.sets.append(set)
            }
            next += 1
        }
        try? context.save()
    }

    static func addSet(to entry: WorkoutExercise, context: ModelContext) {
        let last = entry.sortedSets.last
        let set = SetEntry(order: (last?.order ?? -1) + 1,
                           weight: last?.weight ?? 0,
                           reps: last?.reps ?? 0)
        context.insert(set)
        entry.sets.append(set)
        try? context.save()
    }

    static func delete(_ set: SetEntry, context: ModelContext) {
        set.entry?.sets.removeAll { $0 === set }
        context.delete(set)
        try? context.save()
    }

    static func delete(_ entry: WorkoutExercise, context: ModelContext) {
        entry.workout?.entries.removeAll { $0 === entry }
        context.delete(entry)
        try? context.save()
    }

    /// Series de la última vez que hiciste este ejercicio EN ESTE gimnasio (solo entrenos reales).
    static func previousSets(for exercise: Exercise?, gym: Gym?, excluding current: Workout) -> [SetEntry] {
        guard let exercise else { return [] }
        let past = exercise.usages.filter { usage in
            guard let w = usage.workout, w !== current, !w.isTemplate, w.endedAt != nil else { return false }
            return gym == nil || w.gym === gym
        }
        let latest = past.max {
            ($0.workout?.startedAt ?? .distantPast) < ($1.workout?.startedAt ?? .distantPast)
        }
        return latest?.sortedSets ?? []
    }

    // MARK: Récords

    /// Mayor peso levantado en este ejercicio en entrenos terminados (sin contar el actual)
    static func bestWeight(for exercise: Exercise?, excluding current: Workout) -> Double {
        guard let exercise else { return 0 }
        var best: Double = 0
        for usage in exercise.usages {
            guard let w = usage.workout, w !== current, !w.isTemplate, w.endedAt != nil else { continue }
            for set in usage.sets where set.done && set.reps > 0 {
                best = max(best, set.weight)
            }
        }
        return best
    }

    // MARK: Superseries

    static func supersetLabel(for entry: WorkoutExercise, in workout: Workout) -> String? {
        guard entry.supersetGroup != 0 else { return nil }
        let groups = Array(Set(workout.entries.map(\.supersetGroup).filter { $0 != 0 })).sorted()
        guard let index = groups.firstIndex(of: entry.supersetGroup) else { return nil }
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return "Superserie \(letters[index % letters.count])"
    }

    static func next(after entry: WorkoutExercise, in workout: Workout) -> WorkoutExercise? {
        let sorted = workout.sortedEntries
        guard let i = sorted.firstIndex(where: { $0 === entry }), i + 1 < sorted.count else { return nil }
        return sorted[i + 1]
    }

    /// Une este ejercicio con el siguiente en una superserie
    static func linkWithNext(_ entry: WorkoutExercise, in workout: Workout, context: ModelContext) {
        guard let next = next(after: entry, in: workout) else { return }
        let group = entry.supersetGroup != 0 ? entry.supersetGroup : (workout.entries.map(\.supersetGroup).max() ?? 0) + 1
        if next.supersetGroup != 0 && next.supersetGroup != group {
            let old = next.supersetGroup
            for e in workout.entries where e.supersetGroup == old { e.supersetGroup = group }
        }
        entry.supersetGroup = group
        next.supersetGroup = group
        try? context.save()
    }

    static func unlink(_ entry: WorkoutExercise, in workout: Workout, context: ModelContext) {
        let group = entry.supersetGroup
        guard group != 0 else { return }
        entry.supersetGroup = 0
        let rest = workout.entries.filter { $0.supersetGroup == group }
        if rest.count == 1 { rest[0].supersetGroup = 0 }
        try? context.save()
    }

    /// En una superserie, el descanso empieza tras el último ejercicio del grupo
    static func shouldRest(after entry: WorkoutExercise, in workout: Workout) -> Bool {
        guard entry.supersetGroup != 0 else { return true }
        let members = workout.sortedEntries.filter { $0.supersetGroup == entry.supersetGroup }
        return members.last === entry
    }

    // MARK: Ordenar ejercicios

    /// Sube (-1) o baja (+1) un ejercicio en el entreno o la rutina
    static func move(_ entry: WorkoutExercise, by offset: Int, in workout: Workout, context: ModelContext) {
        var sorted = workout.sortedEntries
        guard let i = sorted.firstIndex(where: { $0 === entry }) else { return }
        let j = i + offset
        guard j >= 0, j < sorted.count else { return }
        // Al moverlo, sale de su superserie (las superseries van seguidas)
        if entry.supersetGroup != 0 { unlink(entry, in: workout, context: context) }
        sorted.swapAt(i, j)
        for (index, e) in sorted.enumerated() { e.order = index }
        try? context.save()
    }

    // MARK: Notas por ejercicio y gimnasio

    static func note(for exercise: Exercise?, gym: Gym?) -> ExerciseNote? {
        exercise?.noteEntries.first { $0.gym === gym }
    }

    static func setNote(_ text: String, for exercise: Exercise?, gym: Gym?, context: ModelContext) {
        guard let exercise else { return }
        let isEmpty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if let existing = note(for: exercise, gym: gym) {
            if isEmpty {
                exercise.noteEntries.removeAll { $0 === existing }
                context.delete(existing)
            } else {
                existing.text = text
            }
        } else if !isEmpty {
            let new = ExerciseNote(text: text)
            context.insert(new)
            new.gym = gym
            exercise.noteEntries.append(new)
        }
    }

    /// Al terminar: borra series sin marcar y ejercicios vacíos.
    static func cleanUp(_ workout: Workout, context: ModelContext) {
        for entry in workout.entries {
            let pending = entry.sets.filter { !$0.done }
            let hasDone = entry.sets.contains { $0.done }
            pending.forEach { delete($0, context: context) }
            if !hasDone { delete(entry, context: context) }
        }
        try? context.save()
    }
}

// MARK: - Ejercicios iniciales

enum Seed {
    static let exercises: [(String, String)] = [
        ("Press banca con barra", "Pecho"), ("Press inclinado con mancuernas", "Pecho"),
        ("Aperturas en polea", "Pecho"), ("Fondos", "Pecho"),
        ("Dominadas", "Espalda"), ("Jalón al pecho", "Espalda"), ("Remo con barra", "Espalda"),
        ("Remo en polea baja", "Espalda"), ("Peso muerto", "Espalda"),
        ("Press militar", "Hombros"), ("Elevaciones laterales", "Hombros"), ("Face pull", "Hombros"),
        ("Curl con barra", "Bíceps"), ("Curl martillo", "Bíceps"),
        ("Extensión de tríceps en polea", "Tríceps"), ("Press francés", "Tríceps"),
        ("Sentadilla", "Cuádriceps"), ("Prensa de piernas", "Cuádriceps"),
        ("Extensión de cuádriceps", "Cuádriceps"), ("Zancadas", "Cuádriceps"),
        ("Peso muerto rumano", "Isquiotibiales"), ("Curl femoral", "Isquiotibiales"),
        ("Hip thrust", "Glúteos"), ("Elevación de gemelos", "Gemelos"),
        ("Plancha", "Core"), ("Crunch en polea", "Core")
    ]

    static func insertIfNeeded(_ context: ModelContext) {
        guard !UserDefaults.standard.bool(forKey: "seeded") else { return }
        let count = (try? context.fetchCount(FetchDescriptor<Exercise>())) ?? 0
        if count == 0 {
            for (name, muscle) in exercises {
                context.insert(Exercise(name: name, muscle: muscle))
            }
        }
        UserDefaults.standard.set(true, forKey: "seeded")
    }
}
