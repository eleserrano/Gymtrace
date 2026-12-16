import SwiftUI
import SwiftData

/// Mejor serie de un ejercicio
struct PersonalRecord: Identifiable {
    let id: PersistentIdentifier
    let name: String
    let muscle: String
    let weight: Double
    let reps: Int
    let date: Date
    let gym: String

    /// 1RM estimado (fórmula de Epley)
    var oneRepMax: Double { reps <= 1 ? weight : weight * (1 + Double(reps) / 30) }
}

enum RecordMath {
    static func records(from exercises: [Exercise]) -> [PersonalRecord] {
        exercises.compactMap { (exercise: Exercise) -> PersonalRecord? in
            var best: (entry: SetEntry, workout: Workout)?
            for usage in exercise.usages {
                guard let w = usage.workout, !w.isTemplate, w.endedAt != nil else { continue }
                for set in usage.sets where set.done && set.reps > 0 {
                    if let current = best {
                        if set.weight > current.entry.weight
                            || (set.weight == current.entry.weight && set.reps > current.entry.reps) {
                            best = (entry: set, workout: w)
                        }
                    } else {
                        best = (entry: set, workout: w)
                    }
                }
            }
            guard let best, best.entry.weight > 0 else { return nil }
            return PersonalRecord(id: exercise.persistentModelID, name: exercise.name, muscle: exercise.muscle,
                                  weight: best.entry.weight, reps: best.entry.reps, date: best.workout.startedAt,
                                  gym: best.workout.gym?.name ?? "Sin gimnasio")
        }
    }
}

/// Fila del perfil que lleva a la lista de récords
struct RecordsSummaryRow: View {
    let count: Int

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trophy.fill")
                .font(.title3)
                .foregroundStyle(.orange)
                .frame(width: 36, height: 36)
                .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text("Récords personales").font(.headline)
                Text(count == 1 ? "1 ejercicio con récord" : "\(count) ejercicios con récord")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Lista de tus mejores marcas, agrupadas por grupo muscular
struct RecordsView: View {
    @Query(sort: \Exercise.name) private var exercises: [Exercise]

    private struct MuscleGroup: Identifiable {
        let muscle: String
        let records: [PersonalRecord]
        var id: String { muscle }
    }

    private var grouped: [MuscleGroup] {
        let all = RecordMath.records(from: exercises)
        let byMuscle = Dictionary(grouping: all, by: \.muscle)
        let order = Muscles.all + byMuscle.keys.filter { !Muscles.all.contains($0) }.sorted()
        return order.compactMap { muscle -> MuscleGroup? in
            guard let list = byMuscle[muscle], !list.isEmpty else { return nil }
            return MuscleGroup(muscle: muscle,
                               records: list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
        }
    }

    var body: some View {
        List {
            if grouped.isEmpty {
                ContentUnavailableView("Aún no hay récords", systemImage: "trophy",
                                       description: Text("Termina entrenos y aquí verás tu mejor marca de cada ejercicio."))
                    .listRowSeparator(.hidden)
            }
            ForEach(grouped) { group in
                Section(group.muscle) {
                    ForEach(group.records) { record in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.name).font(.body.weight(.semibold))
                                Text("\(Fmt.shortDate(record.date)) · \(record.gym)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(Fmt.weight(record.weight)) kg × \(record.reps)")
                                    .font(.body.weight(.bold).monospacedDigit())
                                Text("1RM est. \(Fmt.weight(record.oneRepMax.rounded())) kg")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle("Récords personales")
        .navigationBarTitleDisplayMode(.inline)
    }
}
