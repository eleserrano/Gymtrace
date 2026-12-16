import ActivityKit
import SwiftUI

// ============================================================
// Datos de la Actividad en directo (pantalla de bloqueo y Dynamic Island).
// IMPORTANTE: este archivo va en la app (Gymtrace) Y en el widget (GymtraceWidgets).
// Los dos tienen que ser iguales.
// ============================================================

struct WorkoutActivityAttributes: ActivityAttributes {
    /// Lo que cambia durante el entreno
    public struct ContentState: Codable, Hashable {
        /// Series hechas / series totales del entreno
        var completedSets: Int
        var totalSets: Int
        /// Ejercicio que toca ahora ("" si aún no hay ejercicios)
        var exerciseName: String
        /// Serie que toca de ese ejercicio (1, 2, 3…) y cuántas tiene
        var setNumber: Int
        var exerciseSets: Int
        /// Kg y reps apuntados en la serie que toca (0 = sin apuntar)
        var weight: Double
        var reps: Int
        /// Todas las series marcadas
        var allDone: Bool
    }

    /// Lo que no cambia
    var name: String
    var gymName: String
    var startedAt: Date
    var key: String
    var accent: String
}

/// Mismos colores de acento que en Ajustes
func liveAccentColor(_ raw: String) -> Color {
    switch raw {
    case "azul": return Color(red: 0.16, green: 0.47, blue: 1.00)
    case "morado": return Color(red: 0.55, green: 0.36, blue: 0.96)
    case "naranja": return Color(red: 1.00, green: 0.55, blue: 0.15)
    case "verde": return Color(red: 0.13, green: 0.72, blue: 0.45)
    case "rojo": return Color(red: 0.94, green: 0.27, blue: 0.27)
    default: return Color(red: 1.00, green: 0.30, blue: 0.58) // rosa
    }
}

extension WorkoutActivityAttributes.ContentState {
    /// "60 kg × 10", "60 kg", "× 10" o "" si la serie está vacía
    var setDetail: String {
        let kg = weight.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "es_ES")))
        switch (weight > 0, reps > 0) {
        case (true, true): return "\(kg) kg × \(reps)"
        case (true, false): return "\(kg) kg"
        case (false, true): return "× \(reps) reps"
        default: return ""
        }
    }

    /// "Serie 2 de 4 · 60 kg × 10"
    var setLine: String {
        let base = "Serie \(setNumber) de \(exerciseSets)"
        return setDetail.isEmpty ? base : "\(base) · \(setDetail)"
    }
}
