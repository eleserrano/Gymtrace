import Foundation
import SwiftUI

// ============================================================
// Datos que viajan entre el iPhone y el Apple Watch.
// IMPORTANTE: este archivo debe estar en los DOS targets (iPhone y Watch).
// ============================================================

/// Foto del estado de la app que el iPhone manda al reloj
struct WatchSnapshot: Codable, Equatable {
    var accent: String
    var restSeconds: Int
    var gyms: [WatchGym]
    var active: WatchWorkout?
    var generatedAt: Date
}

struct WatchGym: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var routines: [WatchRoutine]
}

struct WatchRoutine: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var summary: String
}

struct WatchWorkout: Codable, Equatable {
    var id: String
    var name: String
    var gymName: String
    var startedAt: Date
    var exercises: [WatchExercise]
}

struct WatchExercise: Codable, Equatable, Identifiable {
    var id: Int            // posición en el entreno
    var name: String
    var sets: [WatchSet]
}

struct WatchSet: Codable, Equatable, Identifiable {
    var id: Int            // posición en el ejercicio
    var weight: Double
    var reps: Int
    var done: Bool
    var prevWeight: Double?
    var prevReps: Int?
}

/// Órdenes que el reloj manda al iPhone
enum WatchCommand: Codable {
    case requestSnapshot
    case startRoutine(id: String)
    case toggleSet(workoutId: String, exercise: Int, set: Int)
    case updateSet(workoutId: String, exercise: Int, set: Int, weight: Double, reps: Int)
    /// Guarda kg y reps y marca la serie como hecha
    case completeSet(workoutId: String, exercise: Int, set: Int, weight: Double, reps: Int)
    case addSet(workoutId: String, exercise: Int)
    case finish(workoutId: String)
    case discard(workoutId: String)
}

enum WatchKeys {
    static let snapshot = "snapshot"
    static let command = "command"
}

enum WatchCoding {
    static func encode<T: Encodable>(_ value: T) -> Data? {
        try? JSONEncoder().encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        try? JSONDecoder().decode(type, from: data)
    }
}

/// Mismos colores de acento que en Ajustes
func watchAccentColor(_ raw: String) -> Color {
    switch raw {
    case "azul": return Color(red: 0.16, green: 0.47, blue: 1.00)
    case "morado": return Color(red: 0.55, green: 0.36, blue: 0.96)
    case "naranja": return Color(red: 1.00, green: 0.55, blue: 0.15)
    case "verde": return Color(red: 0.13, green: 0.72, blue: 0.45)
    case "rojo": return Color(red: 0.94, green: 0.27, blue: 0.27)
    default: return Color(red: 1.00, green: 0.30, blue: 0.58) // rosa
    }
}

func watchWeight(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...2)))
}

extension Notification.Name {
    /// El reloj ha terminado o descartado el entreno: el iPhone cierra la pantalla del entreno
    static let gymTraceCloseWorkout = Notification.Name("gymTraceCloseWorkout")
}
