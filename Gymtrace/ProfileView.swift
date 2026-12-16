import SwiftUI
import SwiftData
import UIKit

// MARK: - Perfil: tus datos, estadísticas y entrenos guardados

struct ProfileView: View {
    @Environment(\.modelContext) private var context
    @Query private var exercises: [Exercise]
    @Query(sort: \UserProfile.createdAt) private var profiles: [UserProfile]
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]
    @Query(sort: \Gym.name) private var gyms: [Gym]

    @State private var gymFilter: Gym?
    @State private var search = ""
    @State private var calendarMonth = Date.now
    @State private var selectedDay: Date?

    /// Entrenos del día tocado en el calendario
    private var selectedDayWorkouts: [Workout] {
        guard let day = selectedDay else { return [] }
        return allFinished.filter { Fmt.calendar.isDate($0.startedAt, inSameDayAs: day) }
    }
    @State private var workoutToDelete: Workout?
    @State private var editingProfile = false
    @AppStorage("weeklyGoal") private var weeklyGoal = 4

    private var profile: UserProfile? { profiles.first }
    private var activeFilter: Gym? { gyms.first { $0 === gymFilter } }
    private var allFinished: [Workout] { workouts.filter { !$0.isTemplate && $0.endedAt != nil } }
    private var finished: [Workout] {
        let query = search.trimmingCharacters(in: .whitespaces)
        return allFinished.filter { workout in
            guard activeFilter == nil || workout.gym === activeFilter else { return false }
            guard !query.isEmpty else { return true }
            if workout.displayName.localizedStandardContains(query) { return true }
            if (workout.gym?.name ?? "").localizedStandardContains(query) { return true }
            return workout.entries.contains { ($0.exercise?.name ?? "").localizedStandardContains(query) }
        }
    }
    /// Progreso por ejercicio, agrupado en tren superior / inferior / core
    private var progressZones: [(zone: BodyZone, items: [ExerciseProgress])] {
        ProgressMath.byZone(ProgressMath.progress(from: exercises))
    }

    private var confirmingDelete: Binding<Bool> {
        Binding(get: { workoutToDelete != nil }, set: { if !$0 { workoutToDelete = nil } })
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    header
                    stats
                }
                .listRowSeparator(.hidden)

                // Calendario: días entrenados; al tocar un día salen sus entrenos debajo
                Section {
                    WorkoutCalendarGrid(workouts: allFinished, month: $calendarMonth, selectedDay: $selectedDay)
                        .listRowSeparator(.hidden)

                    if let day = selectedDay {
                        if selectedDayWorkouts.isEmpty {
                            Text("Sin entrenos el \(day.formatted(.dateTime.day().month(.wide).locale(Fmt.spanish))).")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(selectedDayWorkouts) { workout in
                                NavigationLink(value: workout) { WorkoutRow(workout: workout) }
                            }
                        }
                    }
                } header: {
                    Text("Calendario")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                        .textCase(nil)
                        .padding(.top, 8)
                }

                Section {
                    NavigationLink {
                        RecordsView()
                    } label: {
                        RecordsSummaryRow(count: RecordMath.records(from: exercises).count)
                    }
                }

                if !progressZones.isEmpty {
                    Section {
                        ForEach(progressZones, id: \.zone) { group in
                            NavigationLink {
                                ZoneProgressView(zone: group.zone)
                            } label: {
                                ProgressZoneRow(zone: group.zone, items: group.items)
                            }
                        }
                    } header: {
                        Text("Progreso")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.primary)
                            .textCase(nil)
                            .padding(.top, 8)
                    }
                }

                Section {
                    if finished.isEmpty {
                        ContentUnavailableView("Sin entrenos",
                                               systemImage: "dumbbell",
                                               description: Text("Los entrenos que termines se guardarán aquí."))
                            .listRowSeparator(.hidden)
                    } else {
                        ForEach(finished) { workout in
                            NavigationLink(value: workout) { WorkoutRow(workout: workout) }
                                .swipeActions {
                                    Button("Eliminar", systemImage: "trash") { workoutToDelete = workout }
                                        .tint(.red)
                                }
                                .contextMenu {
                                    Button("Eliminar entreno", systemImage: "trash", role: .destructive) {
                                        workoutToDelete = workout
                                    }
                                }
                        }
                    }
                } header: {
                    HStack {
                        Text("Mis entrenos")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.primary)
                        Spacer()
                        Menu {
                            Button("Todos los gimnasios") { gymFilter = nil }
                            ForEach(gyms) { gym in
                                Button(gym.name) { gymFilter = gym }
                            }
                        } label: {
                            Label(activeFilter?.name ?? "Todos", systemImage: "line.3.horizontal.decrease")
                                .font(.subheadline.weight(.medium))
                        }
                    }
                    .textCase(nil)
                    .padding(.top, 8)
                }
            }
            .listStyle(.plain)
            .navigationTitle("Perfil")
            .searchable(text: $search, prompt: "Buscar entreno o ejercicio")
            .navigationDestination(for: Workout.self) { WorkoutDetailView(workout: $0) }
            .toolbar {
                if profile != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Editar") { editingProfile = true }
                    }
                }
            }
            .sheet(isPresented: $editingProfile) { ProfileEditView(profile: profile) }
            .confirmationDialog("¿Eliminar «\(workoutToDelete?.displayName ?? "")»?",
                                isPresented: confirmingDelete, titleVisibility: .visible) {
                Button("Eliminar entreno", role: .destructive) {
                    if let workout = workoutToDelete { context.delete(workout) }
                    workoutToDelete = nil
                }
            } message: {
                Text("Se borrará de tu perfil. No se puede deshacer.")
            }
        }
    }

    // MARK: Cabecera

    @ViewBuilder
    private var header: some View {
        if let profile {
            HStack(spacing: 16) {
                ProfileAvatar(photo: profile.photo, initials: profile.initials, size: 72)
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.displayName)
                        .font(.title2.weight(.bold))
                    Text(details(of: profile))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 8)
        } else {
            Button { editingProfile = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.largeTitle)
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Crea tu perfil")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("Añade tu nombre, foto y datos. Tus entrenos se guardan aquí.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(16)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
        }
    }

    private func details(of profile: UserProfile) -> String {
        var parts: [String] = []
        if profile.bodyWeight > 0 { parts.append("\(Fmt.weight(profile.bodyWeight)) kg") }
        if profile.height > 0 { parts.append("\(Int(profile.height)) cm") }
        parts.append("Desde " + profile.createdAt.formatted(.dateTime.month(.wide).year().locale(Fmt.spanish)))
        return parts.joined(separator: " · ")
    }

    // MARK: Estadísticas

    private var stats: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                statBox("Entrenos", "\(allFinished.count)")
                statBox("Este mes", "\(thisMonthCount)")
                weekBox
            }
            .fixedSize(horizontal: false, vertical: true)

            if weekDays >= weeklyGoal {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                    Text(weekDays > weeklyGoal
                         ? "¡Objetivo semanal superado! \(weekDays)/\(weeklyGoal) días"
                         : "¡Objetivo semanal completado! 💪")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                }
                .foregroundStyle(.green)
                .padding(12)
                .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    /// Días distintos con entreno terminado esta semana (lunes a domingo)
    private var weekDays: Int {
        let cal = Fmt.calendar
        let days = allFinished
            .filter { cal.isDate($0.startedAt, equalTo: .now, toGranularity: .weekOfYear) }
            .map { cal.startOfDay(for: $0.startedAt) }
        return Set(days).count
    }

    private var weekBox: some View {
        let done = weekDays >= weeklyGoal
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(weekDays)/\(weeklyGoal)")
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(done ? Color.green : Color.primary)
            ProgressView(value: min(1, Double(weekDays) / Double(max(weeklyGoal, 1))))
                .tint(done ? Color.green : nil)
            Text("Esta semana")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private var thisMonthCount: Int {
        allFinished.filter { Calendar.current.isDate($0.startedAt, equalTo: .now, toGranularity: .month) }.count
    }

    private var totalVolume: String {
        let kg = allFinished.reduce(0) { $0 + $1.volume }
        guard kg >= 1000 else { return "\(Fmt.weight(kg)) kg" }
        return (kg / 1000).formatted(.number.precision(.fractionLength(1)).locale(Fmt.spanish)) + " t"
    }

    private func statBox(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Avatar

struct ProfileAvatar: View {
    let photo: Data?
    let initials: String
    var size: CGFloat = 72

    var body: some View {
        Group {
            if let photo, let image = UIImage(data: photo) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Circle().fill(TintShapeStyle().opacity(0.18))
                    if initials.isEmpty {
                        Image(systemName: "person.fill")
                            .font(.system(size: size * 0.4))
                            .foregroundStyle(.tint)
                    } else {
                        Text(initials)
                            .font(.system(size: size * 0.36, weight: .semibold, design: .rounded))
                            .foregroundStyle(.tint)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

struct WorkoutRow: View {
    let workout: Workout

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(workout.displayName)
                .font(.headline)
            Text(Fmt.dateTime(workout.startedAt))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 14) {
                Label(workout.gym?.name ?? "Sin gimnasio", systemImage: "mappin")
                Label(Fmt.duration(workout.duration), systemImage: "clock")
                Label("\(Fmt.weight(workout.volume)) kg", systemImage: "scalemass")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            ForEach(Array(workout.sortedEntries.prefix(4))) { entry in
                Text("\(entry.sets.count) × \(entry.exercise?.name ?? "Ejercicio eliminado")")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if workout.entries.count > 4 {
                Text("+\(workout.entries.count - 4) más")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct WorkoutDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let workout: Workout

    @State private var renaming = false
    @State private var newName = ""
    @State private var savedAsRoutine = false
    @State private var confirmDelete = false
    @State private var sharing = false

    var body: some View {
        List {
            Section {
                LabeledContent("Fecha", value: Fmt.dateTime(workout.startedAt))
                LabeledContent("Gimnasio", value: workout.gym?.name ?? "Sin gimnasio")
                LabeledContent("Duración", value: Fmt.duration(workout.duration))
                LabeledContent("Volumen", value: "\(Fmt.weight(workout.volume)) kg")
            }
            ForEach(workout.sortedEntries) { entry in
                Section(entry.exercise?.name ?? "Ejercicio eliminado") {
                    ForEach(Array(entry.sortedSets.enumerated()), id: \.element.id) { index, set in
                        HStack {
                            Text("\(index + 1)")
                                .foregroundStyle(.secondary)
                                .frame(width: 28, alignment: .leading)
                            Text("\(Fmt.weight(set.weight)) kg × \(set.reps)")
                                .monospacedDigit()
                            Spacer()
                        }
                    }
                }
            }
            Section {
                Button("Eliminar entreno", role: .destructive) { confirmDelete = true }
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(workout.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button("Renombrar", systemImage: "pencil") {
                    newName = workout.name
                    renaming = true
                }
                Button("Compartir resumen", systemImage: "square.and.arrow.up") {
                    sharing = true
                }
                Button("Guardar como rutina", systemImage: "square.and.arrow.down") {
                    WorkoutActions.saveAsRoutine(workout, context: context)
                    savedAsRoutine = true
                }
                Divider()
                Button("Eliminar entreno", systemImage: "trash", role: .destructive) {
                    confirmDelete = true
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
        .alert("Renombrar entreno", isPresented: $renaming) {
            TextField("Nombre", text: $newName)
            Button("Cancelar", role: .cancel) { }
            Button("Guardar") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { workout.name = name }
            }
        }
        .sheet(isPresented: $sharing) {
            WorkoutShareView(workout: workout, title: "Resumen del entreno")
        }
        .alert("Rutina guardada", isPresented: $savedAsRoutine) {
            Button("OK") { }
        } message: {
            Text("La tienes en Entreno, en las rutinas de \(workout.gym?.name ?? "tu gimnasio").")
        }
        .confirmationDialog("¿Eliminar este entreno?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar entreno", role: .destructive, action: deleteWorkout)
        } message: {
            Text("Se borrará de tu perfil. No se puede deshacer.")
        }
    }

    private func deleteWorkout() {
        dismiss()
        let w = workout, ctx = context
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600)) // volver atrás antes de borrar
            ctx.delete(w)
            try? ctx.save()
        }
    }
}
