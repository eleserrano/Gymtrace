import ActivityKit
import Foundation
import SwiftData
import UserNotifications

/// Entreno en curso en la pantalla de bloqueo + aviso cada hora mientras siga abierto.
@MainActor
final class LiveWorkoutManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = LiveWorkoutManager()

    /// Avisos a la 1 h, 2 h, 3 h… (hasta 12 h) desde que empezó el entreno
    private let reminderPrefix = "entreno-en-curso-"
    private let maxReminderHours = 12
    private var reminderIds: [String] { (1...maxReminderHours).map { "\(reminderPrefix)\($0)" } }
    /// Último estado enviado a la pantalla de bloqueo (para no repetir envíos)
    private var lastState: WorkoutActivityAttributes.ContentState?
    /// Las actualizaciones se mandan en fila, una detrás de otra, para que nunca llegue una vieja después de una nueva
    private var updateTask: Task<Void, Never>?
    /// Para saber qué ejercicio estás haciendo: el último en el que has marcado una serie
    private var trackedKey: String?
    private var doneCounts: [ObjectIdentifier: Int] = [:]
    private var focusEntry: ObjectIdentifier?
    private var container: ModelContainer?

    static let category = "ENTRENO_EN_CURSO"
    static let saveAction = "GUARDAR"
    static let discardAction = "DESCARTAR"

    /// Se llama al abrir la app
    func setup(container: ModelContainer) {
        self.container = container
        // La pantalla de bloqueo ha cambiado de diseño: se quita la antigua y se crea de nuevo al abrir el entreno
        if UserDefaults.standard.integer(forKey: "liveActivityVersion") < 2 {
            endActivities()
            UserDefaults.standard.set(2, forKey: "liveActivityVersion")
        }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        // Botones dentro del aviso "¿Sigues entrenando?"
        let save = UNNotificationAction(identifier: Self.saveAction, title: "Guardar entreno", options: [])
        let discard = UNNotificationAction(identifier: Self.discardAction, title: "Descartar entreno",
                                           options: [.destructive])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [save, discard],
                                   intentIdentifiers: [], options: [])
        ])
    }

    /// Se llama cada vez que empieza o termina un entreno (y al volver a la app)
    func sync(active workout: Workout?) {
        guard let workout else {
            endActivities()
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: reminderIds)
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: reminderIds)
            return
        }
        let key = Self.key(for: workout)

        // Actividad en directo (una sola, la de este entreno)
        let activities = Activity<WorkoutActivityAttributes>.activities
        for activity in activities where activity.attributes.key != key {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        if activities.contains(where: { $0.attributes.key == key }) {
            refresh(workout)
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            let attributes = WorkoutActivityAttributes(
                name: workout.displayName,
                gymName: workout.gym?.name ?? "Sin gimnasio",
                startedAt: workout.startedAt,
                key: key,
                accent: UserDefaults.standard.string(forKey: "accent") ?? "rosa"
            )
            let state = makeState(for: workout)
            lastState = state
            _ = try? Activity.request(attributes: attributes, content: .init(state: state, staleDate: nil), pushType: nil)
        }

        scheduleHourlyReminders(for: workout)
    }

    /// Pone al día la pantalla de bloqueo con el ejercicio y la serie que tocan.
    /// Se llama cada vez que cambia algo del entreno (en el iPhone o en el reloj).
    func refresh(_ workout: Workout) {
        let state = makeState(for: workout)
        guard state != lastState else { return }
        lastState = state
        let key = Self.key(for: workout)
        let content = ActivityContent(state: state, staleDate: nil)
        let previous = updateTask
        updateTask = Task {
            await previous?.value // en orden: primero termina la anterior
            for activity in Activity<WorkoutActivityAttributes>.activities where activity.attributes.key == key {
                await activity.update(content)
            }
        }
    }

    /// Calcula qué ejercicio estás haciendo y qué serie toca
    private func makeState(for workout: Workout) -> WorkoutActivityAttributes.ContentState {
        let key = Self.key(for: workout)
        if key != trackedKey {
            trackedKey = key
            doneCounts = [:]
            focusEntry = nil
        }

        let entries = workout.sortedEntries.filter { $0.exercise != nil }
        var counts: [ObjectIdentifier: Int] = [:]
        for entry in entries {
            let id = ObjectIdentifier(entry)
            let done = entry.sets.filter(\.done).count
            counts[id] = done
            // Si acabas de marcar una serie aquí, este es el ejercicio que estás haciendo
            if let old = doneCounts[id], done > old { focusEntry = id }
        }
        doneCounts = counts

        let pending: (WorkoutExercise) -> Bool = { entry in entry.sets.contains { !$0.done } }
        /// En una superserie se van alternando los ejercicios
        func pick(_ entry: WorkoutExercise) -> WorkoutExercise? {
            guard entry.supersetGroup != 0 else { return pending(entry) ? entry : nil }
            return entries
                .filter { $0.supersetGroup == entry.supersetGroup && pending($0) }
                .min { (counts[ObjectIdentifier($0)] ?? 0) < (counts[ObjectIdentifier($1)] ?? 0) }
        }

        var current: WorkoutExercise?
        if let focus = focusEntry, let index = entries.firstIndex(where: { ObjectIdentifier($0) == focus }) {
            current = pick(entries[index])
                ?? entries[(index + 1)...].first(where: pending).flatMap(pick)
                ?? entries.first(where: pending).flatMap(pick)
        } else {
            current = entries.first(where: pending).flatMap(pick)
        }

        let allSets = entries.flatMap(\.sets)
        let completed = allSets.filter(\.done).count
        let allDone = !allSets.isEmpty && completed == allSets.count

        guard let current else {
            // Sin series pendientes: se enseña el último ejercicio
            let last = entries.last
            return .init(completedSets: completed, totalSets: allSets.count,
                         exerciseName: last?.exercise?.name ?? "",
                         setNumber: last?.sets.count ?? 0, exerciseSets: last?.sets.count ?? 0,
                         weight: 0, reps: 0, allDone: allDone)
        }
        let sets = current.sortedSets
        let nextIndex = sets.firstIndex { !$0.done } ?? 0
        let next = sets[nextIndex]
        return .init(completedSets: completed, totalSets: allSets.count,
                     exerciseName: current.exercise?.name ?? "",
                     setNumber: nextIndex + 1, exerciseSets: sets.count,
                     weight: next.weight, reps: next.reps, allDone: false)
    }

    private func endActivities() {
        lastState = nil
        trackedKey = nil
        updateTask?.cancel()
        updateTask = nil
        for activity in Activity<WorkoutActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    // MARK: - Aviso cada hora

    private func scheduleHourlyReminders(for workout: Workout) {
        let center = UNUserNotificationCenter.current()
        let name = workout.displayName
        let start = workout.startedAt
        let prefix = reminderPrefix
        let maxHours = maxReminderHours
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            for hour in 1...maxHours {
                let fireDate = start.addingTimeInterval(Double(hour) * 3600)
                let interval = fireDate.timeIntervalSinceNow
                guard interval > 1 else { continue } // las horas que ya pasaron no se repiten
                let content = UNMutableNotificationContent()
                content.title = "¿Sigues entrenando?"
                content.body = hour == 1
                    ? "Llevas 1 hora con «\(name)». Si ya has terminado, guárdalo o descártalo."
                    : "Llevas \(hour) horas con «\(name)». Si ya has terminado, guárdalo o descártalo."
                content.sound = .default
                content.categoryIdentifier = "ENTRENO_EN_CURSO"
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
                center.add(UNNotificationRequest(identifier: "\(prefix)\(hour)", content: content, trigger: trigger))
            }
        }
    }

    /// Identifica el entreno (por su hora de inicio)
    static func key(for workout: Workout) -> String {
        String(Int(workout.startedAt.timeIntervalSince1970))
    }

    // MARK: - Mostrar avisos también con la app abierta

    /// Botones del aviso: guardar o descartar el entreno sin abrir la app
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        Task { @MainActor in
            LiveWorkoutManager.shared.handleNotificationAction(action)
            completionHandler()
        }
    }

    private func handleNotificationAction(_ action: String) {
        guard action == Self.saveAction || action == Self.discardAction,
              let context = container?.mainContext else { return }
        let workouts = (try? context.fetch(FetchDescriptor<Workout>())) ?? []
        guard let workout = workouts.first(where: { !$0.isTemplate && $0.endedAt == nil }) else { return }

        // Si la pantalla del entreno está abierta, se cierra
        NotificationCenter.default.post(name: .gymTraceCloseWorkout, object: nil)
        sync(active: nil)

        if action == Self.saveAction && !workout.completedSets.isEmpty {
            let name = workout.name.trimmingCharacters(in: .whitespaces)
            workout.name = name.isEmpty ? Fmt.defaultWorkoutName(workout.startedAt) : name
            workout.endedAt = .now
            try? context.save()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                WorkoutActions.cleanUp(workout, context: context)
                PhoneWatchBridge.shared.pushSnapshot()
            }
        } else {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                context.delete(workout)
                try? context.save()
                PhoneWatchBridge.shared.pushSnapshot()
            }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
