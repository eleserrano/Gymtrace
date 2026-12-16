import SwiftUI
import SwiftData

/// Crear o editar una rutina: mismos ejercicios y series que un entreno, pero sin cronómetro ni checks.
struct RoutineEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var routine: Workout
    let isNew: Bool

    @State private var showingPicker = false
    @State private var confirmDelete = false
    @FocusState private var nameFocused: Bool

    private var trimmedName: String { routine.name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            List {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Nombre (p. ej. Pierna)", text: $routine.name)
                        .font(.title2.weight(.bold))
                        .focused($nameFocused)
                        .submitLabel(.done)
                    Label(routine.gym?.name ?? "Sin gimnasio", systemImage: "mappin")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .listRowSeparator(.hidden)

                if routine.entries.isEmpty {
                    Text("Añade los ejercicios y series que sueles hacer. Los pesos y repeticiones que pongas aquí se rellenarán solos al empezar la rutina.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                        .listRowSeparator(.hidden)
                }

                ForEach(routine.sortedEntries) { entry in
                    ExerciseSection(entry: entry, workout: routine, showsCheck: false) { }
                }

                Section {
                    Button { showingPicker = true } label: {
                        Label("Añadir ejercicio", systemImage: "plus")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .listRowSeparator(.hidden)

                    if !isNew {
                        Button("Eliminar rutina", role: .destructive) { confirmDelete = true }
                            .frame(maxWidth: .infinity)
                            .buttonStyle(.borderless)
                            .listRowSeparator(.hidden)
                    }
                }
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "Nueva rutina" : "Editar rutina")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isNew {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancelar", action: deleteAndClose)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: save)
                        .disabled(trimmedName.isEmpty)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Listo") { dismissKeyboard() }
                }
            }
            .interactiveDismissDisabled()
            .sheet(isPresented: $showingPicker) {
                ExercisePickerView(gym: routine.gym) { selected in
                    WorkoutActions.add(selected, to: routine, context: context)
                }
            }
            .confirmationDialog("¿Eliminar esta rutina?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Eliminar", role: .destructive, action: deleteAndClose)
            }
            .onAppear { if isNew { nameFocused = true } }
        }
    }

    private func save() {
        routine.name = trimmedName
        try? context.save()
        dismiss()
    }

    private func deleteAndClose() {
        dismiss()
        let r = routine, ctx = context
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600)) // dejar que se cierre la hoja
            ctx.delete(r)
            try? ctx.save()
        }
    }
}
