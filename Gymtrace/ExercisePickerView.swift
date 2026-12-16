import SwiftUI
import SwiftData

// MARK: - Selector de ejercicios (selección múltiple)

struct ExercisePickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Exercise.name) private var exercises: [Exercise]

    let gym: Gym?
    let onAdd: ([Exercise]) -> Void

    @State private var search = ""
    @State private var selected: [Exercise] = []
    @State private var showAll = false
    @State private var creating = false

    private var filtered: [Exercise] {
        exercises.filter { ex in
            (showAll || ex.isAvailable(in: gym)) &&
            (search.isEmpty || ex.name.localizedStandardContains(search) || ex.muscle.localizedStandardContains(search))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if gym != nil {
                    Picker("Mostrar", selection: $showAll) {
                        Text("Este gimnasio").tag(false)
                        Text("Todos").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                }

                // Agrupados: tren superior, tren inferior, core y cardio
                ForEach(Muscles.byZone(filtered), id: \.zone) { group in
                    Section {
                        ForEach(group.exercises) { exercise in
                            Button { toggle(exercise) } label: { row(exercise) }
                                .buttonStyle(.plain)
                        }
                    } header: {
                        Label(group.zone.rawValue, systemImage: group.zone.icon)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .textCase(nil)
                    }
                }

                Button("Crear ejercicio nuevo", systemImage: "plus") { creating = true }
                    .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .searchable(text: $search, prompt: "Buscar ejercicio")
            .navigationTitle("Añadir ejercicio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selected.isEmpty ? "Añadir" : "Añadir (\(selected.count))") {
                        onAdd(selected)
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
            .sheet(isPresented: $creating) {
                ExerciseEditView(exercise: nil, defaultGym: gym)
            }
        }
    }

    private func row(_ exercise: Exercise) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name).font(.body)
                Text(exercise.muscle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let i = selected.firstIndex(where: { $0 === exercise }) {
                Text("\(i + 1)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(.tint, in: Circle())
            }
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }

    private func toggle(_ exercise: Exercise) {
        if let i = selected.firstIndex(where: { $0 === exercise }) {
            selected.remove(at: i)
        } else {
            selected.append(exercise)
        }
    }
}

// MARK: - Crear / editar ejercicio

struct ExerciseEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Gym.name) private var gyms: [Gym]

    let exercise: Exercise?
    var defaultGym: Gym? = nil

    @State private var name = ""
    @State private var muscle = Muscles.all[0]
    @State private var selectedGyms: [Gym] = []
    @State private var loaded = false

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nombre", text: $name)
                Picker("Grupo muscular", selection: $muscle) {
                    ForEach(BodyZone.allCases) { zone in
                        Section(zone.rawValue) {
                            ForEach(zone.muscles, id: \.self) { Text($0).tag($0) }
                        }
                    }
                }

                if !gyms.isEmpty {
                    Section {
                        ForEach(gyms) { gym in
                            Toggle(gym.name, isOn: binding(for: gym))
                        }
                    } header: {
                        Text("Disponible en")
                    } footer: {
                        Text("Si no marcas ninguno, aparecerá en todos los gimnasios.")
                    }
                }
            }
            .navigationTitle(exercise == nil ? "Nuevo ejercicio" : "Editar ejercicio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: save).disabled(trimmedName.isEmpty)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func binding(for gym: Gym) -> Binding<Bool> {
        Binding(
            get: { selectedGyms.contains { $0 === gym } },
            set: { on in
                if on { selectedGyms.append(gym) } else { selectedGyms.removeAll { $0 === gym } }
            }
        )
    }

    private func load() {
        guard !loaded else { return }
        if let exercise {
            name = exercise.name
            muscle = Muscles.all.contains(exercise.muscle) ? exercise.muscle : "Otro"
            selectedGyms = exercise.gyms
        } else if let defaultGym {
            selectedGyms = [defaultGym]
        }
        loaded = true
    }

    private func save() {
        let target: Exercise
        if let exercise {
            target = exercise
        } else {
            target = Exercise(name: trimmedName, muscle: muscle)
            context.insert(target)
        }
        target.name = trimmedName
        target.muscle = muscle
        target.gyms = selectedGyms
        dismiss()
    }
}
