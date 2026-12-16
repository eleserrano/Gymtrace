import Foundation
import SwiftData
import WatchConnectivity

/// Conecta el iPhone con el Apple Watch: le manda el estado y aplica lo que se hace en el reloj.
@MainActor
final class PhoneWatchBridge: NSObject, WCSessionDelegate {
    static let shared = PhoneWatchBridge()

    private var container: ModelContainer?
    private var pendingPush: Task<Void, Never>?
    /// Entrenos que el reloj acaba de descartar (se ocultan mientras se borran)
    private var hiddenIds: Set<String> = []

    func start(container: ModelContainer) {
        self.container = container
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()

        // Cada vez que se guardan datos en el iPhone, avisa al reloj
        _ = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                PhoneWatchBridge.shared.schedulePush()
                HomeWidgetData.scheduleUpdate()
            }
        }
    }

    /// Agrupa varios guardados seguidos en un solo envío
    func schedulePush() {
        pendingPush?.cancel()
        pendingPush = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self.pushSnapshot()
        }
    }

    func pushSnapshot() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              let data = snapshotData() else { return }
        let payload: [String: Any] = [WatchKeys.snapshot: data]
        try? WCSession.default.updateApplicationContext(payload)
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        }
    }

    // MARK: - Estado para el reloj

    func snapshotData() -> Data? {
        guard let snapshot = makeSnapshot() else { return nil }
        return WatchCoding.encode(snapshot)
    }

    private func makeSnapshot() -> WatchSnapshot? {
        guard let context = container?.mainContext else { return nil }
        let workouts = (try? context.fetch(FetchDescriptor<Workout>())) ?? []
        let gyms = ((try? context.fetch(FetchDescriptor<Gym>())) ?? [])
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        func routineInfo(_ r: Workout) -> WatchRoutine {
            let names = r.sortedEntries.compactMap { $0.exercise?.name }
            return WatchRoutine(id: Self.idString(r), name: r.displayName,
                                summary: names.isEmpty ? "Sin ejercicios" : names.joined(separator: " · "))
        }

        let routines = workouts.filter(\.isTemplate)
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        var groups: [WatchGym] = gyms.compactMap { gym in
            let list = routines.filter { $0.gym === gym }
            return list.isEmpty ? nil : WatchGym(id: Self.idString(gym), name: gym.name, routines: list.map(routineInfo))
        }
        let noGym = routines.filter { $0.gym == nil }
        if !noGym.isEmpty {
            groups.append(WatchGym(id: "sin-gimnasio", name: "Sin gimnasio", routines: noGym.map(routineInfo)))
        }

        var active: WatchWorkout?
        if let w = workouts.first(where: { !$0.isTemplate && $0.endedAt == nil && !hiddenIds.contains(Self.idString($0)) }) {
            let exercises = w.sortedEntries.enumerated().map { e, entry in
                let previous = WorkoutActions.previousSets(for: entry.exercise, gym: w.gym, excluding: w)
                let sets = entry.sortedSets.enumerated().map { s, set in
                    WatchSet(id: s, weight: set.weight, reps: set.reps, done: set.done,
                             prevWeight: s < previous.count ? previous[s].weight : nil,
                             prevReps: s < previous.count ? previous[s].reps : nil)
                }
                return WatchExercise(id: e, name: entry.exercise?.name ?? "Ejercicio eliminado", sets: sets)
            }
            active = WatchWorkout(id: Self.idString(w), name: w.displayName,
                                  gymName: w.gym?.name ?? "Sin gimnasio", startedAt: w.startedAt, exercises: exercises)
        }

        let defaults = UserDefaults.standard
        let rest = defaults.object(forKey: "restSeconds") as? Int ?? 90
        return WatchSnapshot(accent: defaults.string(forKey: "accent") ?? "rosa", restSeconds: rest,
                             gyms: groups, active: active, generatedAt: .now)
    }

    // MARK: - Órdenes del reloj

    private func handle(_ command: WatchCommand) {
        guard let context = container?.mainContext else { return }
        let workouts = (try? context.fetch(FetchDescriptor<Workout>())) ?? []
        func workout(_ id: String) -> Workout? { workouts.first { Self.idString($0) == id } }
        func findSet(_ wid: String, _ e: Int, _ s: Int) -> (Workout, WorkoutExercise, SetEntry)? {
            guard let w = workout(wid), e < w.sortedEntries.count else { return nil }
            let entry = w.sortedEntries[e]
            guard s < entry.sortedSets.count else { return nil }
            return (w, entry, entry.sortedSets[s])
        }

        switch command {
        case .requestSnapshot:
            break

        case .startRoutine(let id):
            let hasActive = workouts.contains { !$0.isTemplate && $0.endedAt == nil }
            if !hasActive, let routine = workout(id), routine.isTemplate {
                let started = WorkoutActions.start(from: routine, context: context)
                try? context.save()
                LiveWorkoutManager.shared.sync(active: started)
            }

        case .toggleSet(let wid, let e, let s):
            if case let (w, entry, item)? = findSet(wid, e, s) {
                if item.done {
                    item.done = false
                } else {
                    let previous = WorkoutActions.previousSets(for: entry.exercise, gym: w.gym, excluding: w)
                    if s < previous.count {
                        if item.weight == 0 { item.weight = previous[s].weight }
                        if item.reps == 0 { item.reps = previous[s].reps }
                    }
                    item.done = true
                }
            }

        case .updateSet(let wid, let e, let s, let weight, let reps):
            if case let (_, _, item)? = findSet(wid, e, s) {
                item.weight = max(0, weight)
                item.reps = max(0, reps)
            }

        case .completeSet(let wid, let e, let s, let weight, let reps):
            if case let (_, _, item)? = findSet(wid, e, s) {
                item.weight = max(0, weight)
                item.reps = max(0, reps)
                item.done = true
            }

        case .addSet(let wid, let e):
            if let w = workout(wid), e < w.sortedEntries.count {
                WorkoutActions.addSet(to: w.sortedEntries[e], context: context)
            }

        case .finish(let wid):
            if let w = workout(wid) {
                NotificationCenter.default.post(name: .gymTraceCloseWorkout, object: nil)
                if w.completedSets.isEmpty {
                    discardLater(w, context: context)
                } else {
                    let name = w.name.trimmingCharacters(in: .whitespaces)
                    w.name = name.isEmpty ? Fmt.defaultWorkoutName(w.startedAt) : name
                    w.endedAt = .now
                    try? context.save()
                    // Esperamos a que se cierre la pantalla del iPhone antes de limpiar series
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1))
                        WorkoutActions.cleanUp(w, context: context)
                        PhoneWatchBridge.shared.pushSnapshot()
                    }
                }
            }

        case .discard(let wid):
            if let w = workout(wid) {
                NotificationCenter.default.post(name: .gymTraceCloseWorkout, object: nil)
                discardLater(w, context: context)
            }
        }

        try? context.save()
        pushSnapshot()

        // Pantalla de bloqueo y avisos al día con lo que se hace en el reloj
        let active = ((try? context.fetch(FetchDescriptor<Workout>())) ?? [])
            .first { !$0.isTemplate && $0.endedAt == nil && !hiddenIds.contains(Self.idString($0)) }
        if let active {
            LiveWorkoutManager.shared.refresh(active)
        } else {
            LiveWorkoutManager.shared.sync(active: nil)
        }
    }

    private func discardLater(_ w: Workout, context: ModelContext) {
        // Primero se oculta del reloj y se cierra en el iPhone; luego se borra
        let id = Self.idString(w)
        hiddenIds.insert(id)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            context.delete(w)
            try? context.save()
            PhoneWatchBridge.shared.hiddenIds.remove(id)
            PhoneWatchBridge.shared.pushSnapshot()
        }
    }

    private func handle(data: Data) {
        guard let command = WatchCoding.decode(WatchCommand.self, from: data) else { return }
        handle(command)
    }

    // MARK: - Identificadores

    static func idString(_ model: some PersistentModel) -> String {
        (try? JSONEncoder().encode(model.persistentModelID))?.base64EncodedString() ?? ""
    }

    // MARK: - WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in PhoneWatchBridge.shared.pushSnapshot() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        WCSession.default.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in PhoneWatchBridge.shared.pushSnapshot() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let data = message["command"] as? Data else { return }
        Task { @MainActor in PhoneWatchBridge.shared.handle(data: data) }
    }

    /// El reloj pide algo y espera respuesta: se aplica y se le devuelve el estado al momento
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        let data = message["command"] as? Data
        let work = {
            MainActor.assumeIsolated {
                if let data { PhoneWatchBridge.shared.handle(data: data) }
                if let snapshot = PhoneWatchBridge.shared.snapshotData() {
                    replyHandler(["snapshot": snapshot])
                } else {
                    replyHandler([:])
                }
            }
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo["command"] as? Data else { return }
        Task { @MainActor in PhoneWatchBridge.shared.handle(data: data) }
    }
}
