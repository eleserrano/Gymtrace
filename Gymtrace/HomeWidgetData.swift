import Foundation
import SwiftData
import WidgetKit

/// Datos para el widget de la pantalla de inicio (objetivo semanal y racha).
/// Se comparten con el widget mediante un "App Group" (ver PASOS).
@MainActor
enum HomeWidgetData {
    static let appGroup = "group.com.ElenaSerrano.Gymtrace"
    private static var pending: Task<Void, Never>?

    /// Agrupa varios guardados seguidos en una sola actualización
    static func scheduleUpdate() {
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            update(container: SharedModel.container)
        }
    }

    static func update(container: ModelContainer) {
        guard let shared = UserDefaults(suiteName: appGroup) else { return }
        let workouts = ((try? container.mainContext.fetch(FetchDescriptor<Workout>())) ?? [])
            .filter { !$0.isTemplate && $0.endedAt != nil }
            .sorted { $0.startedAt > $1.startedAt }
        let goal = UserDefaults.standard.object(forKey: "weeklyGoal") as? Int ?? 4
        let cal = Fmt.calendar

        // Días entrenados por semana
        func days(inWeekOf date: Date) -> Int {
            Set(workouts.filter { cal.isDate($0.startedAt, equalTo: date, toGranularity: .weekOfYear) }
                    .map { cal.startOfDay(for: $0.startedAt) }).count
        }
        let thisWeek = days(inWeekOf: .now)

        // Racha: semanas seguidas cumpliendo el objetivo (la actual cuenta si ya lo has cumplido)
        var streak = thisWeek >= goal ? 1 : 0
        var week = cal.date(byAdding: .weekOfYear, value: -1, to: .now) ?? .now
        while days(inWeekOf: week) >= goal {
            streak += 1
            guard let previous = cal.date(byAdding: .weekOfYear, value: -1, to: week) else { break }
            week = previous
        }

        shared.set(thisWeek, forKey: "weekDays")
        shared.set(goal, forKey: "weeklyGoal")
        shared.set(streak, forKey: "streakWeeks")
        shared.set(UserDefaults.standard.string(forKey: "accent") ?? "rosa", forKey: "accent")
        shared.set(workouts.first?.displayName, forKey: "lastWorkoutName")
        shared.set(workouts.first?.startedAt, forKey: "lastWorkoutDate")
        shared.set(Date.now, forKey: "updatedAt")
        WidgetCenter.shared.reloadAllTimelines()
        GymTraceShortcuts.updateAppShortcutParameters() // Siri conoce tus rutinas nuevas
    }
}
