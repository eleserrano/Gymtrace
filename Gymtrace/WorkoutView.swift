import SwiftUI
import SwiftData
import UIKit
import Combine

// MARK: - Pantalla de entreno activo

struct WorkoutView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var workout: Workout
    /// Se llama al guardar el entreno (para mostrar el resumen en imagen)
    var onFinish: ((Workout) -> Void)? = nil

    @State private var recordMessage: String?
    @State private var recordTask: Task<Void, Never>?
    @State private var timer = RestTimer()
    @State private var showingPicker = false
    @State private var confirmFinish = false
    @State private var confirmDiscard = false
    @AppStorage("restSeconds") private var restSeconds = 90

    /// Resumen de las series (cambia si cambias kg, reps, marcas o añades series)
    private var syncSignature: String {
        workout.sortedEntries.map { entry in
            "\(entry.exercise?.name ?? "")~\(entry.supersetGroup):" + entry.sortedSets.map { "\($0.weight)-\($0.reps)-\($0.done)" }.joined(separator: ",")
        }.joined(separator: "|") + "#\(workout.name)"
    }

    private var nothingDone: Bool { workout.completedSets.isEmpty }

    var body: some View {
        NavigationStack {
            List {
                TextField("Nombre del entreno", text: $workout.name)
                    .font(.title2.weight(.bold))
                    .submitLabel(.done)
                    .listRowSeparator(.hidden)

                stats
                    .listRowSeparator(.hidden)

                if workout.entries.isEmpty {
                    Text("Añade tu primer ejercicio para empezar.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .listRowSeparator(.hidden)
                }

                ForEach(workout.sortedEntries) { entry in
                    ExerciseSection(entry: entry, workout: workout, onSetCompleted: {
                        // En una superserie, se descansa al terminar el último ejercicio del grupo
                        if WorkoutActions.shouldRest(after: entry, in: workout) {
                            timer.start(TimeInterval(restSeconds))
                        }
                    }, onRecord: { name, weight in
                        showRecord(name: name, weight: weight)
                    })
                }

                Section {
                    Button { showingPicker = true } label: {
                        Label("Añadir ejercicio", systemImage: "plus")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .listRowSeparator(.hidden)

                    Button("Descartar entreno", role: .destructive) { confirmDiscard = true }
                        .frame(maxWidth: .infinity)
                        .buttonStyle(.borderless)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .overlay(alignment: .top) {
                if let recordMessage {
                    Label(recordMessage, systemImage: "trophy.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.orange.gradient, in: Capsule())
                        .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                if timer.endDate != nil {
                    RestTimerBar(timer: timer)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "chevron.down") }
                }
                ToolbarItem(placement: .principal) {
                    Label(workout.gym?.name ?? "Sin gimnasio", systemImage: "mappin")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.weight(.semibold))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Terminar") { confirmFinish = true }
                        .buttonStyle(.borderedProminent)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Listo") { dismissKeyboard() }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showingPicker) {
                ExercisePickerView(gym: workout.gym) { selected in
                    WorkoutActions.add(selected, to: workout, context: context)
                }
            }
            .alert(nothingDone ? "No has completado ninguna serie" : "¿Terminar entreno?",
                   isPresented: $confirmFinish) {
                if !nothingDone {
                    Button("Guardar entreno") { finish() }
                }
                Button("Descartar entreno", role: .destructive) { discard() }
                Button("Seguir entrenando", role: .cancel) { }
            } message: {
                Text(nothingDone ? "Marca al menos una serie o descarta el entreno."
                                 : "Se guardará como «\(workout.displayName)». Las series sin marcar no se guardan. Si lo descartas, no se guardará en tu perfil.")
            }
            .confirmationDialog("¿Descartar este entreno?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Descartar", role: .destructive) { discard() }
            }
            // Si terminas o descartas el entreno desde el Apple Watch, se cierra esta pantalla
            // Cualquier cambio de series, kg o reps en el iPhone llega al reloj
            // y a la pantalla de bloqueo al momento
            .onChange(of: syncSignature) { _, _ in
                try? context.save()
                PhoneWatchBridge.shared.schedulePush()
                LiveWorkoutManager.shared.refresh(workout)
            }
            .onAppear { LiveWorkoutManager.shared.refresh(workout) }
            .onReceive(NotificationCenter.default.publisher(for: .gymTraceCloseWorkout)) { _ in
                timer.stop()
                dismiss()
            }
        }
    }

    private var stats: some View {
        HStack {
            TimelineView(.periodic(from: .now, by: 1)) { tl in
                stat("Duración", Fmt.clock(tl.date.timeIntervalSince(workout.startedAt)))
            }
            stat("Volumen", "\(Fmt.weight(workout.volume)) kg")
            stat("Series", "\(workout.completedSets.count)")
        }
        .padding(.vertical, 4)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "🏆 ¡Nuevo récord!" unos segundos arriba de la pantalla
    private func showRecord(name: String, weight: Double) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.spring) { recordMessage = "¡Nuevo récord! \(name) · \(Fmt.weight(weight)) kg" }
        recordTask?.cancel()
        recordTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation { recordMessage = nil }
        }
    }

    private func finish() {
        timer.stop()
        LiveWorkoutManager.shared.sync(active: nil) // quita "entreno en curso" y los avisos
        let trimmed = workout.name.trimmingCharacters(in: .whitespaces)
        workout.name = trimmed.isEmpty ? Fmt.defaultWorkoutName(workout.startedAt) : trimmed
        workout.endedAt = .now
        try? context.save()
        dismiss()
        let w = workout, ctx = context, callback = onFinish
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600)) // dejar que se cierre la pantalla
            WorkoutActions.cleanUp(w, context: ctx)
            callback?(w)
        }
    }

    private func discard() {
        timer.stop()
        LiveWorkoutManager.shared.sync(active: nil)
        dismiss()
        let w = workout, ctx = context
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            ctx.delete(w)
            try? ctx.save()
        }
    }
}

// MARK: - Bloque de un ejercicio (se usa en entrenos y rutinas)

struct ExerciseSection: View {
    @Environment(\.modelContext) private var context
    let entry: WorkoutExercise
    let workout: Workout
    var showsCheck = true
    let onSetCompleted: () -> Void
    var onRecord: ((String, Double) -> Void)? = nil

    /// Nota de este ejercicio en este gimnasio
    private var noteBinding: Binding<String> {
        Binding(
            get: { WorkoutActions.note(for: entry.exercise, gym: workout.gym)?.text ?? "" },
            set: { WorkoutActions.setNote($0, for: entry.exercise, gym: workout.gym, context: context) }
        )
    }

    var body: some View {
        let previous = WorkoutActions.previousSets(for: entry.exercise, gym: workout.gym, excluding: workout)
        let best = showsCheck ? WorkoutActions.bestWeight(for: entry.exercise, excluding: workout) : 0
        let name = entry.exercise?.name ?? "Ejercicio"

        Section {
            TextField("Añadir nota (p. ej. asiento en el 4)", text: noteBinding, axis: .vertical)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1...3)
                .listRowSeparator(.hidden)

            HStack(spacing: 8) {
                Text("SERIE").frame(width: 40)
                Text("ANTERIOR").frame(maxWidth: .infinity)
                Text("KG").frame(width: 64)
                Text("REPS").frame(width: 56)
                if showsCheck {
                    Image(systemName: "checkmark").frame(width: 36)
                }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .listRowSeparator(.hidden)

            ForEach(Array(entry.sortedSets.enumerated()), id: \.element.id) { index, set in
                let others = entry.sets.filter { $0.done && $0 !== set }.map(\.weight).max() ?? 0
                SetRow(set: set,
                       number: index + 1,
                       previous: index < previous.count ? previous[index] : nil,
                       showsCheck: showsCheck,
                       bestWeight: best,
                       recordThreshold: max(best, others),
                       onRecord: { weight in onRecord?(name, weight) },
                       onCompleted: onSetCompleted)
                    .swipeActions {
                        Button(role: .destructive) {
                            WorkoutActions.delete(set, context: context)
                        } label: {
                            Label("Eliminar", systemImage: "trash")
                        }
                    }
                    .listRowSeparator(.hidden)
            }

            Button {
                WorkoutActions.addSet(to: entry, context: context)
            } label: {
                Label("Añadir serie", systemImage: "plus")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .listRowSeparator(.hidden)
        } header: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    if let label = WorkoutActions.supersetLabel(for: entry, in: workout) {
                        Label(label, systemImage: "link")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(.tint))
                    }
                    Text(entry.exercise?.name ?? "Ejercicio eliminado")
                        .font(.headline)
                        .foregroundStyle(.tint)
                }
                Spacer()
                Menu {
                    if workout.sortedEntries.first !== entry {
                        Button("Subir", systemImage: "arrow.up") {
                            WorkoutActions.move(entry, by: -1, in: workout, context: context)
                        }
                    }
                    if WorkoutActions.next(after: entry, in: workout) != nil {
                        Button("Bajar", systemImage: "arrow.down") {
                            WorkoutActions.move(entry, by: 1, in: workout, context: context)
                        }
                        Divider()
                        Button("Superserie con el siguiente", systemImage: "link") {
                            WorkoutActions.linkWithNext(entry, in: workout, context: context)
                        }
                    }
                    if entry.supersetGroup != 0 {
                        Button("Quitar de la superserie", systemImage: "minus.circle") {
                            WorkoutActions.unlink(entry, in: workout, context: context)
                        }
                    }
                    Button("Quitar ejercicio", systemImage: "trash", role: .destructive) {
                        WorkoutActions.delete(entry, context: context)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .padding(8)
                }
            }
            .textCase(nil)
        }
    }
}

// MARK: - Fila de una serie

struct SetRow: View {
    @Bindable var set: SetEntry
    @AppStorage("accent") private var accent: AccentChoice = .rosa
    let number: Int
    let previous: SetEntry?
    var showsCheck = true
    /// Mejor peso histórico del ejercicio (0 si nunca se ha hecho)
    var bestWeight: Double = 0
    /// Peso a superar para avisar de récord (incluye las otras series de hoy)
    var recordThreshold: Double = 0
    var onRecord: ((Double) -> Void)? = nil
    let onCompleted: () -> Void

    private var isRecord: Bool { self.set.done && bestWeight > 0 && self.set.weight > bestWeight }

    private var repsBinding: Binding<Double> {
        Binding(get: { Double(set.reps) }, set: { set.reps = max(0, Int($0)) })
    }

    private var previousText: String {
        guard let p = previous else { return "—" }
        return "\(Fmt.weight(p.weight)) × \(p.reps)"
    }

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if isRecord {
                    Image(systemName: "trophy.fill")
                        .foregroundStyle(.orange)
                } else {
                    Text("\(number)")
                }
            }
            .font(.subheadline.weight(.semibold))
            .frame(width: 40)

            Button(action: fillFromPrevious) {
                Text(previousText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .disabled(previous == nil)

            NumberField(placeholder: previous.map { Fmt.weight($0.weight) } ?? "0",
                        value: $set.weight)
                .frame(width: 64)

            NumberField(placeholder: previous.map { "\($0.reps)" } ?? "0",
                        value: repsBinding,
                        allowsDecimals: false)
                .frame(width: 56)

            if showsCheck {
                Button(action: toggle) {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(set.done ? Color.white : Color.secondary)
                        .frame(width: 36, height: 32)
                        .background(set.done ? accent.color : Color(.tertiarySystemFill),
                                    in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
        .listRowBackground(set.done ? accent.color.opacity(0.15) : Color.clear)
        .sensoryFeedback(.success, trigger: set.done) { _, new in new }
    }

    private func fillFromPrevious() {
        guard let p = previous else { return }
        set.weight = p.weight
        set.reps = p.reps
    }

    private func toggle() {
        if set.done {
            set.done = false
            return
        }
        // Si no has escrito nada, usa lo de la última vez (como el placeholder)
        if let p = previous {
            if set.weight == 0 { set.weight = p.weight }
            if set.reps == 0 { set.reps = p.reps }
        }
        set.done = true
        dismissKeyboard()
        if bestWeight > 0 && set.weight > recordThreshold {
            onRecord?(set.weight)
        }
        onCompleted()
    }
}

// MARK: - Campo numérico (acepta coma o punto)

struct NumberField: View {
    let placeholder: String
    @Binding var value: Double
    var allowsDecimals = true
    @State private var text = ""

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(allowsDecimals ? .decimalPad : .numberPad)
            .multilineTextAlignment(.center)
            .font(.body.monospacedDigit())
            .padding(.vertical, 6)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
            .onAppear { text = Self.string(from: value) }
            .onChange(of: text) { _, new in
                let parsed = Self.number(from: new)
                if parsed != value { value = parsed }
            }
            .onChange(of: value) { _, new in
                if Self.number(from: text) != new { text = Self.string(from: new) }
            }
    }

    static func number(from string: String) -> Double {
        Double(string.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    static func string(from value: Double) -> String {
        guard value != 0 else { return "" }
        if value.rounded() == value { return String(Int(value)) }
        return String(value).replacingOccurrences(of: ".", with: Locale.current.decimalSeparator ?? ".")
    }
}

// MARK: - Temporizador de descanso

@MainActor
@Observable
final class RestTimer {
    var endDate: Date?
    var total: TimeInterval = 90
    private var task: Task<Void, Never>?

    func start(_ seconds: TimeInterval) {
        total = seconds
        endDate = .now.addingTimeInterval(seconds)
        schedule()
    }

    func add(_ seconds: TimeInterval) {
        guard let end = endDate else { return }
        endDate = end.addingTimeInterval(seconds)
        if seconds > 0 { total += seconds }
        schedule()
    }

    func stop() {
        task?.cancel()
        endDate = nil
    }

    private func schedule() {
        task?.cancel()
        guard let end = endDate else { return }
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            self?.endDate = nil
            }
    }
}

struct RestTimerBar: View {
    let timer: RestTimer

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { tl in
            let remaining = max(0, (timer.endDate ?? tl.date).timeIntervalSince(tl.date))
            VStack(spacing: 10) {
                ProgressView(value: timer.total > 0 ? min(1, remaining / timer.total) : 0)
                HStack {
                    Button("−15") { timer.add(-15) }
                        .buttonStyle(.bordered)
                    Spacer()
                    VStack(spacing: 0) {
                        Text("Descanso").font(.caption).foregroundStyle(.secondary)
                        Text(Fmt.clock(remaining)).font(.title2.monospacedDigit().weight(.semibold))
                    }
                    Spacer()
                    Button("+15") { timer.add(15) }
                        .buttonStyle(.bordered)
                    Button("Saltar") { timer.stop() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .background(.bar)
        }
    }
}
