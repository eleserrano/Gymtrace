import SwiftUI
import SwiftData

/// Qué rutina se está editando y si es nueva
struct RoutineSheet: Identifiable {
    let routine: Workout
    let isNew: Bool
    var id: ObjectIdentifier { ObjectIdentifier(routine) }
}

struct StartView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Gym.name) private var gyms: [Gym]
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]
    @Query(filter: #Predicate<Workout> { $0.isTemplate }, sort: \Workout.name) private var routines: [Workout]

    @State private var selectedGym: Gym?
    @State private var openWorkout: Workout?
    @State private var routineSheet: RoutineSheet?
    @State private var summaryWorkout: Workout?
    @State private var routineToDelete: Workout?
    @State private var showingNewGym = false
    @State private var newGymName = ""

    private var currentGym: Gym? { gyms.first { $0 === selectedGym } }
    private var activeWorkout: Workout? { workouts.first { !$0.isTemplate && $0.endedAt == nil } }
    private var gymRoutines: [Workout] { routines.filter { $0.gym === currentGym } }

    private var confirmingDelete: Binding<Bool> {
        Binding(get: { routineToDelete != nil }, set: { if !$0 { routineToDelete = nil } })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Gimnasio").font(.title3.weight(.bold))
                        gymSelector
                    }

                    if let active = activeWorkout {
                        activeCard(active)
                    } else {
                        Button {
                            openWorkout = WorkoutActions.start(gym: currentGym, context: context)
                        } label: {
                            Label("Empezar entreno vacío", systemImage: "plus")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }

                    routinesSection
                }
                .padding(20)
            }
            .navigationTitle("Entreno")
            .sheet(item: $routineSheet) { RoutineEditorView(routine: $0.routine, isNew: $0.isNew) }
            .alert("Nuevo gimnasio", isPresented: $showingNewGym) {
                TextField("Nombre", text: $newGymName)
                Button("Cancelar", role: .cancel) { newGymName = "" }
                Button("Guardar") { addGym() }
            }
            .confirmationDialog("¿Eliminar la rutina «\(routineToDelete?.displayName ?? "")»?",
                                isPresented: confirmingDelete, titleVisibility: .visible) {
                Button("Eliminar rutina", role: .destructive) {
                    if let routine = routineToDelete { context.delete(routine) }
                    routineToDelete = nil
                }
            } message: {
                Text("Los entrenos que ya hiciste con ella seguirán en tu perfil.")
            }
            .onAppear {
                pickDefaultGym()
                LiveWorkoutManager.shared.sync(active: activeWorkout)
                openRequestedWorkout()
            }
            // Siri o un aviso piden abrir el entreno en curso
            .onChange(of: AppNavigation.shared.openActiveWorkout) { _, _ in openRequestedWorkout() }
            .onChange(of: activeWorkout?.startedAt) { _, _ in
                LiveWorkoutManager.shared.sync(active: activeWorkout)
            }
        }
        .fullScreenCover(item: $openWorkout) { WorkoutView(workout: $0, onFinish: { summaryWorkout = $0 }) }
        .sheet(item: $summaryWorkout) { WorkoutShareView(workout: $0) }
    }

    // MARK: Gimnasio

    private var gymSelector: some View {
        Menu {
            ForEach(gyms) { gym in
                Button { selectedGym = gym } label: {
                    if gym === currentGym {
                        Label(gym.name, systemImage: "checkmark")
                    } else {
                        Text(gym.name)
                    }
                }
            }
            Divider()
            Button("Nuevo gimnasio…", systemImage: "plus") { showingNewGym = true }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "mappin.circle.fill").foregroundStyle(.tint)
                Text(currentGym?.name ?? "Elige un gimnasio")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(14)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
        .disabled(activeWorkout != nil)
    }

    // MARK: Entreno en curso

    private func activeCard(_ workout: Workout) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle().fill(.green).frame(width: 8, height: 8)
                Text("Entreno en curso").font(.subheadline.weight(.semibold))
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { tl in
                    Text(Fmt.clock(tl.date.timeIntervalSince(workout.startedAt)))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Text(workout.displayName).font(.headline)
            Button("Continuar entreno") { openWorkout = workout }
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: Rutinas

    private var routinesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Rutinas").font(.title3.weight(.bold))
                Spacer()
                Button(action: newRoutine) {
                    Label("Nueva", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                }
            }

            if gymRoutines.isEmpty {
                Button(action: newRoutine) {
                    VStack(spacing: 6) {
                        Image(systemName: "list.bullet.rectangle")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("Aún no tienes rutinas aquí")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("Crea tus entrenos de siempre (Pierna, Espalda, Brazo…) y empiézalos con un toque.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(24)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5]))
                            .foregroundStyle(.tertiary)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                ForEach(gymRoutines) { routineCard($0) }
            }
        }
    }

    private func routineCard(_ routine: Workout) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Button { edit(routine) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(routine.displayName)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text(summary(of: routine))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Menu {
                    routineActions(routine)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 28)
                        .contentShape(Rectangle())
                }
            }

            Button("Empezar rutina") {
                openWorkout = WorkoutActions.start(from: routine, context: context)
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(activeWorkout != nil)
            .opacity(activeWorkout != nil ? 0.4 : 1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .contextMenu { routineActions(routine) } // mantener pulsado
    }

    @ViewBuilder
    private func routineActions(_ routine: Workout) -> some View {
        Button("Editar", systemImage: "pencil") { edit(routine) }
        Button("Duplicar", systemImage: "plus.square.on.square") { duplicate(routine) }
        Button("Eliminar", systemImage: "trash", role: .destructive) { routineToDelete = routine }
    }

    private func summary(of routine: Workout) -> String {
        let names = routine.sortedEntries.compactMap { $0.exercise?.name }
        return names.isEmpty ? "Sin ejercicios" : names.joined(separator: " · ")
    }

    // MARK: Acciones

    private func edit(_ routine: Workout) {
        routineSheet = RoutineSheet(routine: routine, isNew: false)
    }

    private func newRoutine() {
        let routine = WorkoutActions.newRoutine(gym: currentGym, context: context)
        routineSheet = RoutineSheet(routine: routine, isNew: true)
    }

    private func duplicate(_ routine: Workout) {
        let copy = WorkoutActions.newRoutine(gym: routine.gym, context: context)
        copy.name = "\(routine.displayName) (copia)"
        WorkoutActions.copyExercises(from: routine, to: copy, context: context)
    }

    private func openRequestedWorkout() {
        guard AppNavigation.shared.openActiveWorkout else { return }
        AppNavigation.shared.openActiveWorkout = false
        if let active = activeWorkout ?? SharedModel.activeWorkout() {
            openWorkout = active
        }
    }

    private func pickDefaultGym() {
        guard currentGym == nil else { return }
        selectedGym = workouts.first(where: { !$0.isTemplate && $0.gym != nil })?.gym ?? gyms.first
    }

    private func addGym() {
        let name = newGymName.trimmingCharacters(in: .whitespaces)
        newGymName = ""
        guard !name.isEmpty else { return }
        let gym = Gym(name: name)
        context.insert(gym)
        selectedGym = gym
    }
}
