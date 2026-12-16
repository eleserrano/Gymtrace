import Foundation
import SwiftData
import SwiftUI
import UIKit

// ============================================================
// Copia de seguridad: todos tus datos en un archivo .json
// ============================================================

struct GymTraceBackup: Codable {
    var version = 1
    var exportedAt: Date
    var gyms: [GymData]
    var exercises: [ExerciseData]
    var workouts: [WorkoutData]
    var notes: [NoteData]
    var profile: ProfileData?
    var settings: SettingsData

    struct GymData: Codable { var id: Int; var name: String; var createdAt: Date }
    struct ExerciseData: Codable { var id: Int; var name: String; var muscle: String; var createdAt: Date; var gymIds: [Int] }
    struct WorkoutData: Codable {
        var name: String
        var isTemplate: Bool
        var startedAt: Date
        var endedAt: Date?
        var gymId: Int?
        var entries: [EntryData]
    }
    struct EntryData: Codable { var exerciseId: Int?; var order: Int; var supersetGroup: Int; var sets: [SetData] }
    struct SetData: Codable { var order: Int; var weight: Double; var reps: Int; var done: Bool }
    struct NoteData: Codable { var exerciseId: Int; var gymId: Int?; var text: String }
    struct ProfileData: Codable { var name: String; var bodyWeight: Double; var height: Double; var photo: Data?; var createdAt: Date }
    struct SettingsData: Codable { var accent: String?; var appearance: String?; var restSeconds: Int?; var weeklyGoal: Int? }
}

enum BackupError: LocalizedError {
    case unreadable
    var errorDescription: String? { "El archivo no es una copia de GymTrace válida." }
}

@MainActor
enum BackupService {
    /// Crea el archivo de copia y devuelve dónde está
    static func export(context: ModelContext) throws -> URL {
        let gyms = try context.fetch(FetchDescriptor<Gym>())
        let exercises = try context.fetch(FetchDescriptor<Exercise>())
        let workouts = try context.fetch(FetchDescriptor<Workout>())
        let notes = try context.fetch(FetchDescriptor<ExerciseNote>())
        let profile = try context.fetch(FetchDescriptor<UserProfile>()).first

        var gymIds: [ObjectIdentifier: Int] = [:]
        for (i, g) in gyms.enumerated() { gymIds[ObjectIdentifier(g)] = i }
        var exerciseIds: [ObjectIdentifier: Int] = [:]
        for (i, e) in exercises.enumerated() { exerciseIds[ObjectIdentifier(e)] = i }
        func gymId(_ g: Gym?) -> Int? { g.flatMap { gymIds[ObjectIdentifier($0)] } }
        func exerciseId(_ e: Exercise?) -> Int? { e.flatMap { exerciseIds[ObjectIdentifier($0)] } }

        let defaults = UserDefaults.standard
        let backup = GymTraceBackup(
            exportedAt: .now,
            gyms: gyms.enumerated().map { GymTraceBackup.GymData(id: $0.offset, name: $0.element.name, createdAt: $0.element.createdAt) },
            exercises: exercises.enumerated().map { i, e in
                GymTraceBackup.ExerciseData(id: i, name: e.name, muscle: e.muscle, createdAt: e.createdAt, gymIds: e.gyms.compactMap { gymId($0) })
            },
            workouts: workouts.map { w in
                GymTraceBackup.WorkoutData(name: w.name, isTemplate: w.isTemplate, startedAt: w.startedAt, endedAt: w.endedAt,
                      gymId: gymId(w.gym),
                      entries: w.sortedEntries.map { entry in
                          GymTraceBackup.EntryData(exerciseId: exerciseId(entry.exercise), order: entry.order,
                                supersetGroup: entry.supersetGroup,
                                sets: entry.sortedSets.map { GymTraceBackup.SetData(order: $0.order, weight: $0.weight, reps: $0.reps, done: $0.done) })
                      })
            },
            notes: notes.compactMap { n -> GymTraceBackup.NoteData? in
                guard let e = exerciseId(n.exercise) else { return nil }
                return GymTraceBackup.NoteData(exerciseId: e, gymId: gymId(n.gym), text: n.text)
            },
            profile: profile.map { GymTraceBackup.ProfileData(name: $0.name, bodyWeight: $0.bodyWeight, height: $0.height,
                                         photo: $0.photo, createdAt: $0.createdAt) },
            settings: GymTraceBackup.SettingsData(accent: defaults.string(forKey: "accent"),
                            appearance: defaults.string(forKey: "appearance"),
                            restSeconds: defaults.object(forKey: "restSeconds") as? Int,
                            weeklyGoal: defaults.object(forKey: "weeklyGoal") as? Int)
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(backup)
        let day = Date.now.formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("GymTrace copia \(day).json")
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Sustituye todos los datos por los de la copia
    static func restore(from url: URL, context: ModelContext) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let backup = try? decoder.decode(GymTraceBackup.self, from: data) else { throw BackupError.unreadable }

        // 1) Borrar lo que hay
        try context.fetch(FetchDescriptor<Workout>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<ExerciseNote>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<Exercise>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<Gym>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<UserProfile>()).forEach { context.delete($0) }
        try context.save()

        // 2) Crear lo de la copia
        var gyms: [Int: Gym] = [:]
        for g in backup.gyms {
            let gym = Gym(name: g.name)
            gym.createdAt = g.createdAt
            context.insert(gym)
            gyms[g.id] = gym
        }
        var exercises: [Int: Exercise] = [:]
        for e in backup.exercises {
            let exercise = Exercise(name: e.name, muscle: e.muscle)
            exercise.createdAt = e.createdAt
            context.insert(exercise)
            exercise.gyms = e.gymIds.compactMap { gyms[$0] }
            exercises[e.id] = exercise
        }
        for w in backup.workouts {
            let workout = Workout(name: w.name, isTemplate: w.isTemplate, startedAt: w.startedAt)
            context.insert(workout)
            workout.endedAt = w.endedAt
            workout.gym = w.gymId.flatMap { gyms[$0] }
            for e in w.entries {
                let entry = WorkoutExercise(order: e.order)
                context.insert(entry)
                entry.exercise = e.exerciseId.flatMap { exercises[$0] }
                entry.supersetGroup = e.supersetGroup
                workout.entries.append(entry)
                for s in e.sets {
                    let set = SetEntry(order: s.order, weight: s.weight, reps: s.reps)
                    set.done = s.done
                    context.insert(set)
                    entry.sets.append(set)
                }
            }
        }
        for n in backup.notes {
            guard let exercise = exercises[n.exerciseId] else { continue }
            let note = ExerciseNote(text: n.text)
            context.insert(note)
            note.gym = n.gymId.flatMap { gyms[$0] }
            exercise.noteEntries.append(note)
        }
        if let p = backup.profile {
            let profile = UserProfile()
            context.insert(profile)
            profile.name = p.name
            profile.bodyWeight = p.bodyWeight
            profile.height = p.height
            profile.photo = p.photo
            profile.createdAt = p.createdAt
        }
        try context.save()

        // 3) Ajustes
        let defaults = UserDefaults.standard
        if let v = backup.settings.accent { defaults.set(v, forKey: "accent") }
        if let v = backup.settings.appearance { defaults.set(v, forKey: "appearance") }
        if let v = backup.settings.restSeconds { defaults.set(v, forKey: "restSeconds") }
        if let v = backup.settings.weeklyGoal { defaults.set(v, forKey: "weeklyGoal") }
        defaults.set(true, forKey: "seeded")

        LiveWorkoutManager.shared.sync(active: SharedModel.activeWorkout())
        PhoneWatchBridge.shared.pushSnapshot()
    }
}

/// Hoja de compartir de iOS (para guardar la copia en Archivos, enviarla por email…)
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ExportedFile: Identifiable {
    let url: URL
    var id: URL { url }
}
