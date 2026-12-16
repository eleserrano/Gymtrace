import SwiftUI
import WatchKit

func watchClock(_ seconds: TimeInterval) -> String {
    let s = max(0, Int(seconds.rounded(.up)))
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}

// ============================================================
// Pantalla principal del reloj
// ============================================================

struct WatchRootView: View {
    @Environment(WatchStore.self) private var store

    var body: some View {
        NavigationStack {
            if let snapshot = store.snapshot {
                if let workout = snapshot.active {
                    WatchWorkoutView(workout: workout)
                } else {
                    WatchRoutinesView(snapshot: snapshot)
                }
            } else {
                WatchWaitingView()
            }
        }
        .tint(watchAccentColor(store.snapshot?.accent ?? "rosa"))
    }
}

/// Primera vez: todavía no ha llegado nada del iPhone
struct WatchWaitingView: View {
    @Environment(WatchStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: "dumbbell.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.tint)
                Text("Abre GymTrace en tu iPhone")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Text("Tus rutinas aparecerán aquí.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Reintentar") { store.refresh() }
                    .padding(.top, 4)
                if !store.connectionStatus.isEmpty {
                    Text(store.connectionStatus)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.top, 8)
        }
        .navigationTitle("GymTrace")
    }
}

// ============================================================
// Rutinas (agrupadas por gimnasio)
// ============================================================

struct WatchRoutinesView: View {
    @Environment(WatchStore.self) private var store
    let snapshot: WatchSnapshot
    @State private var pending: WatchRoutine?

    private var confirming: Binding<Bool> {
        Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
    }

    var body: some View {
        List {
            if store.isStarting {
                HStack {
                    ProgressView().frame(width: 24)
                    Text("Empezando…")
                }
            }

            if snapshot.gyms.isEmpty {
                Text("Crea tus rutinas en el iPhone y aparecerán aquí.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }

            ForEach(snapshot.gyms) { gym in
                Section(gym.name) {
                    ForEach(gym.routines) { routine in
                        Button {
                            pending = routine
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(routine.name).font(.headline)
                                Text(routine.summary)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .disabled(store.isStarting)
                    }
                }
            }
        }
        .navigationTitle("Rutinas")
        .confirmationDialog(pending?.name ?? "", isPresented: confirming, titleVisibility: .visible) {
            Button("Empezar") {
                if let routine = pending { store.startRoutine(routine) }
                pending = nil
            }
            Button("Cancelar", role: .cancel) { pending = nil }
        }
    }
}

// ============================================================
// Entreno en curso
// ============================================================

struct WatchWorkoutView: View {
    @Environment(WatchStore.self) private var store
    let workout: WatchWorkout
    @State private var confirmFinish = false

    private var hasDone: Bool { workout.exercises.contains { $0.sets.contains(where: \.done) } }

    var body: some View {
        List {
            VStack(alignment: .leading, spacing: 2) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(watchClock(context.date.timeIntervalSince(workout.startedAt)))
                        .font(.title2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.tint)
                }
                Label(workout.gymName, systemImage: "mappin")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .listRowBackground(Color.clear)

            if store.restEnd != nil {
                WatchRestRow()
            }

            ForEach(workout.exercises) { exercise in
                let done = exercise.sets.filter(\.done).count
                NavigationLink(value: exercise.id) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(exercise.name)
                            .font(.headline)
                            .lineLimit(2)
                        Text("\(done)/\(exercise.sets.count) series")
                            .font(.caption2)
                            .foregroundStyle(done > 0 && done == exercise.sets.count ? AnyShapeStyle(TintShapeStyle()) : AnyShapeStyle(Color.secondary))
                    }
                }
            }

            Button {
                confirmFinish = true
            } label: {
                Label("Terminar", systemImage: "flag.checkered")
                    .frame(maxWidth: .infinity)
            }
            .foregroundStyle(.tint)
        }
        .navigationTitle(workout.name)
        .navigationDestination(for: Int.self) { index in
            WatchExerciseView(index: index)
        }
        .confirmationDialog(hasDone ? "¿Terminar entreno?" : "No has marcado ninguna serie",
                            isPresented: $confirmFinish, titleVisibility: .visible) {
            if hasDone {
                Button("Guardar entreno") { store.finish(save: true) }
            }
            Button("Descartar", role: .destructive) { store.finish(save: false) }
            Button("Seguir", role: .cancel) {}
        }
    }
}

/// Cuenta atrás del descanso
struct WatchRestRow: View {
    @Environment(WatchStore.self) private var store

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let remaining = max(0, (store.restEnd ?? context.date).timeIntervalSince(context.date))
            VStack(spacing: 6) {
                Text("Descanso")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(watchClock(remaining))
                    .font(.title.monospacedDigit().weight(.bold))
                ProgressView(value: store.restTotal > 0 ? min(1, remaining / store.restTotal) : 0)
                HStack {
                    Button("+15") { store.addRest(15) }
                        .buttonStyle(.bordered)
                    Button("Saltar") { store.stopRest() }
                        .buttonStyle(.borderedProminent)
                }
                .font(.footnote)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// ============================================================
// Series de un ejercicio
// ============================================================

struct SetRef: Identifiable, Hashable {
    let exercise: Int
    let set: Int
    var id: String { "\(exercise)-\(set)" }
}

struct WatchExerciseView: View {
    @Environment(WatchStore.self) private var store
    let index: Int
    @State private var editing: SetRef?

    var body: some View {
        if let workout = store.snapshot?.active, index < workout.exercises.count {
            let exercise = workout.exercises[index]
            List {
                if store.restEnd != nil {
                    WatchRestRow()
                }

                ForEach(exercise.sets) { item in
                    Button {
                        editing = SetRef(exercise: index, set: item.id)
                    } label: {
                        WatchSetRow(item: item)
                    }
                    .listRowBackground(item.done ? watchAccentColor(store.snapshot?.accent ?? "rosa").opacity(0.3) : nil)
                    .swipeActions(edge: .leading) {
                        Button {
                            store.toggleSet(exercise: index, set: item.id)
                        } label: {
                            Label(item.done ? "Desmarcar" : "Hecho",
                                  systemImage: item.done ? "arrow.uturn.backward" : "checkmark")
                        }
                        .tint(item.done ? .gray : .green)
                    }
                }

                Button {
                    store.addSet(exercise: index)
                } label: {
                    Label("Añadir serie", systemImage: "plus")
                }

                Text("Toca una serie para poner kg y reps. Desliza a la derecha para marcarla rápido.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            .navigationTitle(exercise.name)
            .sheet(item: $editing) { ref in
                WatchSetEditor(ref: ref)
            }
        } else {
            Text("Entreno terminado")
                .foregroundStyle(.secondary)
        }
    }
}

struct WatchSetRow: View {
    let item: WatchSet

    private var hasValues: Bool { item.weight > 0 || item.reps > 0 }

    var body: some View {
        HStack(spacing: 8) {
            Text("\(item.id + 1)")
                .font(.headline)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 0) {
                if hasValues {
                    Text("\(watchWeight(item.weight)) kg × \(item.reps)")
                        .font(.body.monospacedDigit())
                } else if let pw = item.prevWeight, let pr = item.prevReps {
                    Text("\(watchWeight(pw)) kg × \(pr)")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text("— kg × —")
                        .foregroundStyle(.secondary)
                }
                if hasValues, let pw = item.prevWeight, let pr = item.prevReps {
                    Text("Anterior: \(watchWeight(pw)) × \(pr)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(item.done ? AnyShapeStyle(TintShapeStyle()) : AnyShapeStyle(Color.secondary))
        }
    }
}

// ============================================================
// Editar kg y reps (botones o corona digital)
// ============================================================

struct WatchSetEditor: View {
    @Environment(WatchStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let ref: SetRef

    enum Field { case weight, reps }

    @State private var weight: Double = 0
    @State private var reps: Double = 0
    @State private var loaded = false
    @FocusState private var focus: Field?

    private var roundedWeight: Double { (weight * 2).rounded() / 2 }
    private var roundedReps: Int { Int(reps.rounded()) }

    private var currentSet: WatchSet? {
        guard let workout = store.snapshot?.active, ref.exercise < workout.exercises.count,
              ref.set < workout.exercises[ref.exercise].sets.count else { return nil }
        return workout.exercises[ref.exercise].sets[ref.set]
    }

    private var isDone: Bool { currentSet?.done ?? false }

    private var exerciseName: String {
        guard let workout = store.snapshot?.active, ref.exercise < workout.exercises.count else { return "" }
        return workout.exercises[ref.exercise].name
    }

    private var previousText: String? {
        guard let pw = currentSet?.prevWeight, let pr = currentSet?.prevReps else { return nil }
        return "Anterior: \(watchWeight(pw)) kg × \(pr)"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                VStack(spacing: 0) {
                    Text(exerciseName)
                        .font(.headline)
                        .foregroundStyle(.tint)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    Text("Serie \(ref.set + 1)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                valueBox(title: "KG", text: watchWeight(weight), field: .weight,
                         minus: { weight = max(0, weight - 2.5) }, plus: { weight += 2.5 })
                    .focusable()
                    .focused($focus, equals: .weight)
                    .digitalCrownRotation($weight, from: 0, through: 500, by: 0.5,
                                          sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)

                valueBox(title: "REPS", text: "\(Int(reps.rounded()))", field: .reps,
                         minus: { reps = max(0, reps.rounded() - 1) }, plus: { reps = reps.rounded() + 1 })
                    .focusable()
                    .focused($focus, equals: .reps)
                    .digitalCrownRotation($reps, from: 0, through: 100, by: 1,
                                          sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)

                if let previous = previousText {
                    Text(previous)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if isDone {
                    Button {
                        store.updateSet(exercise: ref.exercise, set: ref.set, weight: roundedWeight, reps: roundedReps)
                        dismiss()
                    } label: {
                        Label("Guardar", systemImage: "checkmark")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Desmarcar serie") {
                        store.updateSet(exercise: ref.exercise, set: ref.set, weight: roundedWeight, reps: roundedReps)
                        store.toggleSet(exercise: ref.exercise, set: ref.set)
                        dismiss()
                    }
                    .font(.footnote)
                } else {
                    Button {
                        store.completeSet(exercise: ref.exercise, set: ref.set, weight: roundedWeight, reps: roundedReps)
                        dismiss()
                    } label: {
                        Label("Hecho", systemImage: "checkmark")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Guardar sin marcar") {
                        store.updateSet(exercise: ref.exercise, set: ref.set, weight: roundedWeight, reps: roundedReps)
                        dismiss()
                    }
                    .font(.footnote)
                }
            }
        }
        .navigationTitle("Serie \(ref.set + 1)")
        .onAppear(perform: load)
    }

    private func valueBox(title: String, text: String, field: Field,
                          minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack {
                Button(action: minus) { Image(systemName: "minus") }
                    .buttonStyle(.bordered)
                    .frame(width: 44)
                Text(text)
                    .font(.title2.monospacedDigit().weight(.bold))
                    .frame(maxWidth: .infinity)
                    .onTapGesture { focus = field }
                Button(action: plus) { Image(systemName: "plus") }
                    .buttonStyle(.bordered)
                    .frame(width: 44)
            }
        }
        .padding(6)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(focus == field ? AnyShapeStyle(TintShapeStyle()) : AnyShapeStyle(Color.clear), lineWidth: 2)
        )
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let workout = store.snapshot?.active, ref.exercise < workout.exercises.count,
           ref.set < workout.exercises[ref.exercise].sets.count {
            let item = workout.exercises[ref.exercise].sets[ref.set]
            weight = item.weight > 0 ? item.weight : (item.prevWeight ?? 0)
            reps = Double(item.reps > 0 ? item.reps : (item.prevReps ?? 0))
        }
        focus = .weight
    }
}
