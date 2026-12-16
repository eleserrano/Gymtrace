import Foundation
import Observation
import UserNotifications
import WatchConnectivity
import WatchKit

/// Estado del reloj: lo último que mandó el iPhone + el temporizador de descanso.
@MainActor
@Observable
final class WatchStore {
    static let shared = WatchStore()

    var snapshot: WatchSnapshot?
    var isStarting = false
    var restEnd: Date?
    var restTotal: TimeInterval = 90
    var connectionStatus = ""

    private var restTask: Task<Void, Never>?
    private let cacheKey = "lastSnapshot"
    private let connector = WatchConnector()

    private init() {
        if let data = UserDefaults.standard.data(forKey: cacheKey) {
            snapshot = WatchCoding.decode(WatchSnapshot.self, from: data)
        }
    }

    func start() {
        connector.activate()
        UNUserNotificationCenter.current().delegate = connector
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // MARK: - Datos que llegan del iPhone

    func receive(_ data: Data) {
        guard let new = WatchCoding.decode(WatchSnapshot.self, from: data) else { return }
        // Ignora fotos antiguas que lleguen tarde
        if let current = snapshot, new.generatedAt < current.generatedAt { return }
        snapshot = new
        if new.active != nil { isStarting = false }
        UserDefaults.standard.set(data, forKey: cacheKey)
    }

    func refresh() {
        let s = WCSession.default
        connectionStatus = [
            s.activationState == .activated ? "Conexión activa" : "Conexión no activa",
            s.isCompanionAppInstalled ? "App del iPhone: instalada" : "App del iPhone: no encontrada",
            s.isReachable ? "iPhone: disponible" : "iPhone: no disponible",
        ].joined(separator: "\n")
        send(.requestSnapshot)
        if let context = WCSession.default.receivedApplicationContext[WatchKeys.snapshot] as? Data {
            receive(context)
        }
    }

    // MARK: - Acciones (se aplican al momento en el reloj y se mandan al iPhone)

    func startRoutine(_ routine: WatchRoutine) {
        isStarting = true
        send(.startRoutine(id: routine.id))
        // Si el iPhone no responde en un rato, deja de esperar
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(8))
            self.isStarting = false
        }
    }

    func toggleSet(exercise e: Int, set s: Int) {
        guard var w = snapshot?.active, e < w.exercises.count, s < w.exercises[e].sets.count else { return }
        var item = w.exercises[e].sets[s]
        if item.done {
            item.done = false
        } else {
            if item.weight == 0, let pw = item.prevWeight { item.weight = pw }
            if item.reps == 0, let pr = item.prevReps { item.reps = pr }
            item.done = true
            WKInterfaceDevice.current().play(.success)
            startRest()
        }
        w.exercises[e].sets[s] = item
        snapshot?.active = w
        send(.toggleSet(workoutId: w.id, exercise: e, set: s))
    }

    func updateSet(exercise e: Int, set s: Int, weight: Double, reps: Int) {
        guard var w = snapshot?.active, e < w.exercises.count, s < w.exercises[e].sets.count else { return }
        w.exercises[e].sets[s].weight = weight
        w.exercises[e].sets[s].reps = reps
        snapshot?.active = w
        send(.updateSet(workoutId: w.id, exercise: e, set: s, weight: weight, reps: reps))
    }

    /// Guarda kg y reps y marca la serie como hecha (arranca el descanso)
    func completeSet(exercise e: Int, set s: Int, weight: Double, reps: Int) {
        guard var w = snapshot?.active, e < w.exercises.count, s < w.exercises[e].sets.count else { return }
        w.exercises[e].sets[s].weight = weight
        w.exercises[e].sets[s].reps = reps
        w.exercises[e].sets[s].done = true
        snapshot?.active = w
        WKInterfaceDevice.current().play(.success)
        startRest()
        send(.completeSet(workoutId: w.id, exercise: e, set: s, weight: weight, reps: reps))
    }

    func addSet(exercise e: Int) {
        guard var w = snapshot?.active, e < w.exercises.count else { return }
        let last = w.exercises[e].sets.last
        w.exercises[e].sets.append(WatchSet(id: w.exercises[e].sets.count, weight: last?.weight ?? 0,
                                            reps: last?.reps ?? 0, done: false, prevWeight: nil, prevReps: nil))
        snapshot?.active = w
        send(.addSet(workoutId: w.id, exercise: e))
    }

    func finish(save: Bool) {
        guard let w = snapshot?.active else { return }
        stopRest()
        snapshot?.active = nil
        send(save ? .finish(workoutId: w.id) : .discard(workoutId: w.id))
    }

    private func send(_ command: WatchCommand) {
        guard let data = WatchCoding.encode(command) else { return }
        connector.send(data)
    }

    // MARK: - Descanso (vibra al terminar, también con la muñeca bajada)

    func startRest() {
        let seconds = TimeInterval(snapshot?.restSeconds ?? 90)
        restTotal = seconds
        restEnd = Date.now.addingTimeInterval(seconds)
        scheduleRestEnd()
    }

    func addRest(_ seconds: TimeInterval) {
        guard let end = restEnd else { return }
        restEnd = end.addingTimeInterval(seconds)
        if seconds > 0 { restTotal += seconds }
        scheduleRestEnd()
    }

    func stopRest() {
        restTask?.cancel()
        restEnd = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["rest"])
    }

    private func scheduleRestEnd() {
        restTask?.cancel()
        guard let end = restEnd else { return }
        let remaining = max(1, end.timeIntervalSinceNow)

        // Aviso del sistema por si la app está en segundo plano
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["rest"])
        let content = UNMutableNotificationContent()
        content.title = "¡Descanso terminado!"
        content.body = "Siguiente serie 💪"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: remaining, repeats: false)
        center.add(UNNotificationRequest(identifier: "rest", content: content, trigger: trigger))

        // Vibración si la app está en pantalla
        restTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled else { return }
            WKInterfaceDevice.current().play(.notification)
            self.restEnd = nil
        }
    }
}

/// Recibe y envía datos por WatchConnectivity (los métodos llegan fuera del hilo principal).
final class WatchConnector: NSObject, WCSessionDelegate, UNUserNotificationCenterDelegate {
    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    nonisolated func send(_ data: Data) {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let payload: [String: Any] = ["command": data]
        if session.isReachable {
            session.sendMessage(payload, replyHandler: { reply in
                // El iPhone contesta con el estado actualizado
                guard let snapshot = reply["snapshot"] as? Data else { return }
                Task { @MainActor in WatchStore.shared.receive(snapshot) }
            }, errorHandler: { _ in
                // Si falla, se encola y llegará cuando el iPhone esté disponible
                WCSession.default.transferUserInfo(["command": data])
            })
        } else {
            session.transferUserInfo(payload)
        }
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                 error: Error?) {
        let data = session.receivedApplicationContext["snapshot"] as? Data
        Task { @MainActor in
            if let data { WatchStore.shared.receive(data) }
            WatchStore.shared.refresh()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext["snapshot"] as? Data else { return }
        Task { @MainActor in WatchStore.shared.receive(data) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let data = message["snapshot"] as? Data else { return }
        Task { @MainActor in WatchStore.shared.receive(data) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in WatchStore.shared.refresh() }
    }

    // MARK: Notificaciones: con la app abierta ya vibra el reloj, no hace falta el aviso
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([])
    }
}
