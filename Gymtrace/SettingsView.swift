import SwiftUI
import UniformTypeIdentifiers
import SwiftData

// MARK: - Ajustes

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Gym.name) private var gyms: [Gym]
    @Query private var exercises: [Exercise]
    @AppStorage("restSeconds") private var restSeconds = 90
    @AppStorage("weeklyGoal") private var weeklyGoal = 4
    @AppStorage("accent") private var accent: AccentChoice = .rosa
    @AppStorage("appearance") private var appearance: AppearanceChoice = .claro

    @State private var showingGymAlert = false
    @State private var editingGym: Gym?
    @State private var gymName = ""
    @State private var confirmDeleteWorkouts = false
    @State private var confirmDeleteAll = false
    @State private var exportedFile: ExportedFile?
    @State private var importing = false
    @State private var pendingImport: URL?
    @State private var backupMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Apariencia") {
                    HStack(spacing: 0) {
                        ForEach(AccentChoice.allCases) { choice in
                            Circle()
                                .fill(choice.color)
                                .frame(width: 32, height: 32)
                                .overlay {
                                    if accent == choice {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                                .onTapGesture { accent = choice }
                                .accessibilityLabel(choice.name)
                                .accessibilityAddTraits(.isButton)
                        }
                    }
                    .padding(.vertical, 4)

                    Picker("Fondo", selection: $appearance) {
                        ForEach(AppearanceChoice.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Gimnasios") {
                    ForEach(gyms) { gym in
                        Button {
                            editingGym = gym
                            gymName = gym.name
                            showingGymAlert = true
                        } label: {
                            HStack {
                                Text(gym.name).foregroundStyle(.primary)
                                Spacer()
                                Text(gymSummary(gym))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { offsets in
                        let items = offsets.map { gyms[$0] }
                        for gym in items {
                            // Las rutinas pertenecen al gimnasio: se borran con él
                            gym.workouts.filter(\.isTemplate).forEach { context.delete($0) }
                            context.delete(gym)
                        }
                    }

                    Button("Añadir gimnasio", systemImage: "plus") {
                        editingGym = nil
                        gymName = ""
                        showingGymAlert = true
                    }
                }

                Section {
                    Stepper("\(weeklyGoal) días a la semana", value: $weeklyGoal, in: 1...7)
                } header: {
                    Text("Objetivo semanal")
                } footer: {
                    Text("En tu perfil verás cuántos días has entrenado esta semana (de lunes a domingo).")
                }

                Section("Descanso") {
                    Stepper("Temporizador: \(Fmt.clock(Double(restSeconds)))",
                            value: $restSeconds, in: 15...600, step: 15)
                }

                Section("Biblioteca") {
                    NavigationLink {
                        ExerciseLibraryView()
                    } label: {
                        LabeledContent("Ejercicios", value: "\(exercises.count)")
                    }
                }

                Section {
                    Button {
                        exportBackup()
                    } label: {
                        Label("Exportar copia de seguridad", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        importing = true
                    } label: {
                        Label("Restaurar copia de seguridad", systemImage: "square.and.arrow.down")
                    }
                } header: {
                    Text("Copia de seguridad")
                } footer: {
                    Text("Guarda un archivo con todos tus entrenos, rutinas, gimnasios, notas y perfil (por ejemplo en iCloud Drive). Si borras la app o cambias de móvil, restáuralo aquí.")
                }

                Section {
                    Button("Borrar todos los entrenos", role: .destructive) { confirmDeleteWorkouts = true }
                    Button("Borrar todos los datos", role: .destructive) { confirmDeleteAll = true }
                } header: {
                    Text("Datos")
                } footer: {
                    Text("«Borrar todos los entrenos» vacía tu historial y tu progreso, pero mantiene rutinas, gimnasios y perfil. «Borrar todos los datos» deja la app como recién instalada.")
                }
            }
            .navigationTitle("Ajustes")
            .sheet(item: $exportedFile) { file in
                ShareSheet(items: [file.url])
                    .presentationDetents([.medium, .large])
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result { pendingImport = url }
            }
            .confirmationDialog("¿Restaurar esta copia?",
                                isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
                                titleVisibility: .visible) {
                Button("Restaurar", role: .destructive) {
                    if let url = pendingImport { restoreBackup(from: url) }
                    pendingImport = nil
                }
            } message: {
                Text("Se sustituirán todos los datos actuales por los de la copia.")
            }
            .alert(backupMessage ?? "", isPresented: Binding(get: { backupMessage != nil }, set: { if !$0 { backupMessage = nil } })) {
                Button("OK") { }
            }
            .confirmationDialog("¿Borrar todos los entrenos?", isPresented: $confirmDeleteWorkouts, titleVisibility: .visible) {
                Button("Borrar entrenos", role: .destructive, action: deleteAllWorkouts)
            } message: {
                Text("Se borrará todo tu historial. Las rutinas, gimnasios y perfil se mantienen. No se puede deshacer.")
            }
            .confirmationDialog("¿Borrar todos los datos?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
                Button("Borrar todo", role: .destructive, action: deleteEverything)
            } message: {
                Text("Se borrarán entrenos, rutinas, gimnasios, ejercicios creados y tu perfil. No se puede deshacer.")
            }
            .alert(editingGym == nil ? "Nuevo gimnasio" : "Renombrar gimnasio", isPresented: $showingGymAlert) {
                TextField("Nombre", text: $gymName)
                Button("Cancelar", role: .cancel) { }
                Button("Guardar", action: saveGym)
            }
        }
    }

    private func exportBackup() {
        do {
            exportedFile = ExportedFile(url: try BackupService.export(context: context))
        } catch {
            backupMessage = "No se pudo crear la copia: \(error.localizedDescription)"
        }
    }

    private func restoreBackup(from url: URL) {
        do {
            try BackupService.restore(from: url, context: context)
            backupMessage = "Copia restaurada correctamente."
        } catch {
            backupMessage = error.localizedDescription
        }
    }

    private func gymSummary(_ gym: Gym) -> String {
        let done = gym.workouts.filter { !$0.isTemplate && $0.endedAt != nil }.count
        let routines = gym.workouts.filter(\.isTemplate).count
        return "\(routines) rutinas · \(done) entrenos"
    }

    /// Borra el historial (entrenos hechos o en curso), no las rutinas.
    private func deleteAllWorkouts() {
        let workouts = (try? context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { !$0.isTemplate }))) ?? []
        workouts.forEach { context.delete($0) }
        try? context.save()
    }

    /// Deja la app como recién instalada (y vuelve a cargar los ejercicios de ejemplo).
    private func deleteEverything() {
        ((try? context.fetch(FetchDescriptor<Workout>())) ?? []).forEach { context.delete($0) }
        ((try? context.fetch(FetchDescriptor<Gym>())) ?? []).forEach { context.delete($0) }
        ((try? context.fetch(FetchDescriptor<Exercise>())) ?? []).forEach { context.delete($0) }
        ((try? context.fetch(FetchDescriptor<UserProfile>())) ?? []).forEach { context.delete($0) }
        try? context.save()
        UserDefaults.standard.set(false, forKey: "seeded")
        Seed.insertIfNeeded(context)
        try? context.save()
    }

    private func saveGym() {
        let name = gymName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if let editingGym {
            editingGym.name = name
        } else {
            context.insert(Gym(name: name))
        }
    }
}

// MARK: - Lista de ejercicios (página aparte)

struct ExerciseLibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Exercise.name) private var exercises: [Exercise]

    @State private var search = ""
    @State private var editingExercise: Exercise?
    @State private var creatingExercise = false

    private var filtered: [Exercise] {
        search.isEmpty ? exercises : exercises.filter {
            $0.name.localizedStandardContains(search) || $0.muscle.localizedStandardContains(search)
        }
    }

    var body: some View {
        List {
            // Agrupados: tren superior, tren inferior, core y cardio
            ForEach(Muscles.byZone(filtered), id: \.zone) { group in
                Section {
                    ForEach(group.exercises) { exercise in
                        Button { editingExercise = exercise } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(exercise.name).foregroundStyle(.primary)
                                Text(exercise.gyms.isEmpty
                                     ? exercise.muscle
                                     : "\(exercise.muscle) · \(exercise.gyms.map(\.name).joined(separator: ", "))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { offsets in
                        let items = offsets.map { group.exercises[$0] }
                        items.forEach { context.delete($0) }
                    }
                } header: {
                    Label(group.zone.rawValue, systemImage: group.zone.icon)
                }
            }
        }
        .searchable(text: $search, prompt: "Buscar ejercicio")
        .navigationTitle("Ejercicios")
        .toolbar {
            Button { creatingExercise = true } label: { Image(systemName: "plus") }
        }
        .sheet(item: $editingExercise) { ExerciseEditView(exercise: $0) }
        .sheet(isPresented: $creatingExercise) { ExerciseEditView(exercise: nil) }
    }
}
