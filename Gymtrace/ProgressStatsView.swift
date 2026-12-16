import SwiftUI
import SwiftData
import Charts

// ============================================================
// Progreso por ejercicio, agrupado en tren superior / tren inferior / core y cardio
// ============================================================

// MARK: - Datos

struct ChartPoint: Identifiable {
    let id = UUID()
    let date: Date
    let value: Double
}

/// Una serie hecha (solo lo necesario para las gráficas)
struct SetSnapshot {
    let weight: Double
    let reps: Int

    /// 1RM estimado (fórmula de Epley)
    var oneRepMax: Double { reps <= 1 ? weight : weight * (1 + Double(reps) / 30) }
}

/// Un día en que hiciste el ejercicio
struct ExerciseSession: Identifiable {
    let id = UUID()
    let date: Date
    let gym: Gym?
    let workoutName: String
    let sets: [SetSnapshot]

    var maxWeight: Double { sets.map(\.weight).max() ?? 0 }
    var avgReps: Double { sets.isEmpty ? 0 : Double(sets.map(\.reps).reduce(0, +)) / Double(sets.count) }
    var oneRepMax: Double { sets.map(\.oneRepMax).max() ?? 0 }
    var volume: Double { sets.reduce(0) { $0 + $1.weight * Double($1.reps) } }

    /// "60 × 10 · 60 × 8 · 55 × 10"
    var setsText: String {
        sets.map { "\(Fmt.weight($0.weight)) × \($0.reps)" }.joined(separator: " · ")
    }
}

/// Todo lo que has hecho de un ejercicio
struct ExerciseProgress: Identifiable {
    let exercise: Exercise
    let sessions: [ExerciseSession]   // de más antiguo a más reciente

    var id: PersistentIdentifier { exercise.persistentModelID }
    var zone: BodyZone { BodyZone.of(exercise.muscle) }
    var lastDate: Date { sessions.last?.date ?? .distantPast }

    /// Tendencia del peso máximo (necesita al menos 2 días)
    var trend: Trend? {
        guard sessions.count >= 2, let first = sessions.first, let last = sessions.last else { return nil }
        return Trend(first: first.maxWeight, last: last.maxWeight)
    }
}

/// Qué se dibuja en las gráficas
enum ProgressMetric: String, CaseIterable, Identifiable {
    case weight = "Peso máx."
    case oneRepMax = "1RM est."
    case reps = "Reps"
    case volume = "Volumen"

    var id: Self { self }

    var title: String {
        switch self {
        case .weight: return "Peso máximo"
        case .oneRepMax: return "1RM estimado"
        case .reps: return "Reps por serie"
        case .volume: return "Volumen (kg × reps)"
        }
    }

    func value(_ session: ExerciseSession) -> Double {
        switch self {
        case .weight: return session.maxWeight
        case .oneRepMax: return session.oneRepMax.rounded()
        case .reps: return session.avgReps
        case .volume: return session.volume
        }
    }

    func format(_ value: Double) -> String {
        switch self {
        case .weight, .oneRepMax, .volume: return ProgressMath.kg(value)
        case .reps: return ProgressMath.reps(value) + " reps"
        }
    }
}

enum ProgressMath {
    /// Días en que hiciste el ejercicio (entrenos terminados y con alguna serie marcada)
    static func sessions(of exercise: Exercise) -> [ExerciseSession] {
        exercise.usages.compactMap { usage -> ExerciseSession? in
            guard let workout = usage.workout, !workout.isTemplate, workout.endedAt != nil else { return nil }
            let sets = usage.sortedSets
                .filter { $0.done && $0.reps > 0 }
                .map { SetSnapshot(weight: $0.weight, reps: $0.reps) }
            guard !sets.isEmpty else { return nil }
            return ExerciseSession(date: workout.startedAt, gym: workout.gym,
                                   workoutName: workout.displayName, sets: sets)
        }
        .sorted { $0.date < $1.date }
    }

    /// Ejercicios que ya has hecho alguna vez
    static func progress(from exercises: [Exercise]) -> [ExerciseProgress] {
        exercises.compactMap { exercise -> ExerciseProgress? in
            let sessions = sessions(of: exercise)
            return sessions.isEmpty ? nil : ExerciseProgress(exercise: exercise, sessions: sessions)
        }
    }

    /// Agrupados en tren superior / tren inferior / core y cardio
    static func byZone(_ items: [ExerciseProgress]) -> [(zone: BodyZone, items: [ExerciseProgress])] {
        BodyZone.allCases.compactMap { zone in
            let list = items.filter { $0.zone == zone }
            return list.isEmpty ? nil : (zone, list)
        }
    }

    static func percent(_ first: Double, _ last: Double) -> String {
        guard first > 0 else { return "—" }
        let p = Int(((last - first) / first * 100).rounded())
        return (p > 0 ? "+" : "") + "\(p) %"
    }

    static func reps(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(Fmt.spanish))
    }

    static func kg(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(Fmt.spanish)) + " kg"
    }
}

enum Trend {
    case up, down, flat

    init(first: Double, last: Double) {
        let diff = last - first
        let relative = first > 0 ? diff / first : (diff == 0 ? 0 : 1)
        if abs(relative) < 0.01 { self = .flat } else { self = diff > 0 ? .up : .down }
    }

    var icon: String {
        switch self {
        case .up: return "arrow.up.right"
        case .down: return "arrow.down.right"
        case .flat: return "arrow.right"
        }
    }

    var color: Color {
        switch self {
        case .up: return .green
        case .down: return .red
        case .flat: return .secondary
        }
    }
}

struct TrendBadge: View {
    let first: Double
    let last: Double

    var body: some View {
        let trend = Trend(first: first, last: last)
        Label(ProgressMath.percent(first, last), systemImage: trend.icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(trend.color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(trend.color.opacity(0.12), in: Capsule())
    }
}

// MARK: - Fila del perfil: Tren superior / Tren inferior / Core y cardio

struct ProgressZoneRow: View {
    let zone: BodyZone
    let items: [ExerciseProgress]
    @AppStorage("accent") private var accent: AccentChoice = .rosa

    private var improving: Int { items.filter { $0.trend == .up }.count }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: zone.icon)
                .font(.title3)
                .foregroundStyle(accent.color)
                .frame(width: 36, height: 36)
                .background(accent.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(zone.rawValue).font(.headline)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private var subtitle: String {
        let count = items.count == 1 ? "1 ejercicio" : "\(items.count) ejercicios"
        return improving > 0 ? "\(count) · \(improving) subiendo de peso" : count
    }
}

// MARK: - Lista de ejercicios de una zona, por músculo

struct ZoneProgressView: View {
    let zone: BodyZone
    @Query(sort: \Exercise.name) private var exercises: [Exercise]

    private var byMuscle: [(muscle: String, items: [ExerciseProgress])] {
        let items = ProgressMath.progress(from: exercises).filter { $0.zone == zone }
        let muscles = zone.muscles + Set(items.map(\.exercise.muscle)).subtracting(zone.muscles).sorted()
        return muscles.compactMap { muscle in
            let list = items.filter { $0.exercise.muscle == muscle }.sorted { $0.lastDate > $1.lastDate }
            return list.isEmpty ? nil : (muscle, list)
        }
    }

    var body: some View {
        List {
            if byMuscle.isEmpty {
                ContentUnavailableView("Sin datos todavía", systemImage: zone.icon,
                                       description: Text("Termina entrenos con ejercicios de \(zone.rawValue.lowercased()) para ver tu progreso."))
                    .listRowSeparator(.hidden)
            }
            ForEach(byMuscle, id: \.muscle) { group in
                Section(group.muscle) {
                    ForEach(group.items) { item in
                        NavigationLink {
                            ExerciseProgressView(exercise: item.exercise)
                        } label: {
                            ExerciseProgressRow(item: item)
                        }
                    }
                }
            }
        }
        .navigationTitle(zone.rawValue)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ExerciseProgressRow: View {
    let item: ExerciseProgress
    @AppStorage("accent") private var accent: AccentChoice = .rosa

    var body: some View {
        let points = item.sessions.map { ChartPoint(date: $0.date, value: $0.maxWeight) }
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.exercise.name).font(.headline)
                Text("\(item.sessions.count == 1 ? "1 día" : "\(item.sessions.count) días") · último \(Fmt.shortDate(item.lastDate))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if points.count >= 2, let first = points.first, let last = points.last {
                Chart(points) { p in
                    LineMark(x: .value("Fecha", p.date), y: .value("Peso", p.value))
                        .foregroundStyle(accent.color)
                        .interpolationMethod(.catmullRom)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(width: 64, height: 28)

                TrendBadge(first: first.value, last: last.value)
            } else if let last = points.last {
                Text(ProgressMath.kg(last.value))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Pantalla de progreso de un ejercicio

struct ExerciseProgressView: View {
    let exercise: Exercise

    @AppStorage("accent") private var accent: AccentChoice = .rosa
    @State private var gymFilter: Gym?
    @State private var metric: ProgressMetric = .weight

    private var allSessions: [ExerciseSession] { ProgressMath.sessions(of: exercise) }
    private var gymsUsed: [Gym] {
        var result: [Gym] = []
        for session in allSessions {
            if let gym = session.gym, !result.contains(where: { $0 === gym }) { result.append(gym) }
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    private var activeGym: Gym? { gymsUsed.first { $0 === gymFilter } }

    var body: some View {
        let sessions = allSessions.filter { activeGym == nil || $0.gym === activeGym }
        let points = sessions.map { ChartPoint(date: $0.date, value: metric.value($0)) }

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Métrica", selection: $metric) {
                    ForEach(ProgressMetric.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                chartCard(points)
                analysisCard(sessions)

                if !sessions.isEmpty {
                    Text("Historial")
                        .font(.title3.weight(.bold))
                        .padding(.top, 8)
                    VStack(spacing: 0) {
                        ForEach(Array(sessions.reversed().enumerated()), id: \.element.id) { index, session in
                            if index > 0 { Divider() }
                            historyRow(session)
                        }
                    }
                    .padding(.horizontal, 16)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding(20)
        }
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
        .environment(\.locale, Fmt.spanish)
        .toolbar {
            if gymsUsed.count > 1 {
                Menu {
                    Button("Todos los gimnasios") { gymFilter = nil }
                    ForEach(gymsUsed) { gym in
                        Button(gym.name) { gymFilter = gym }
                    }
                } label: {
                    Label(activeGym?.name ?? "Todos", systemImage: "line.3.horizontal.decrease.circle")
                }
            }
        }
    }

    // MARK: Gráfica

    private func chartCard(_ points: [ChartPoint]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(metric.title).font(.subheadline).foregroundStyle(.secondary)
                    Text(points.last.map { metric.format($0.value) } ?? "—")
                        .font(.title2.weight(.bold).monospacedDigit())
                }
                Spacer()
                if points.count >= 2, let first = points.first, let last = points.last {
                    TrendBadge(first: first.value, last: last.value)
                }
            }

            if points.count >= 2 {
                Chart(points) { p in
                    AreaMark(x: .value("Fecha", p.date), y: .value(metric.title, p.value))
                        .foregroundStyle(LinearGradient(colors: [accent.color.opacity(0.25), accent.color.opacity(0.02)],
                                                        startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.catmullRom)
                    LineMark(x: .value("Fecha", p.date), y: .value(metric.title, p.value))
                        .foregroundStyle(accent.color)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                        .interpolationMethod(.catmullRom)
                    PointMark(x: .value("Fecha", p.date), y: .value(metric.title, p.value))
                        .foregroundStyle(accent.color)
                        .symbolSize(30)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) {
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    }
                }
                .frame(height: 200)
            } else {
                Text(points.isEmpty ? "Aún no hay series hechas de este ejercicio."
                                    : "Haz este ejercicio otro día para ver la gráfica.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: Análisis

    private struct Insight: Identifiable {
        let id = UUID()
        let icon: String
        let color: Color
        let text: String
    }

    private func analysisCard(_ sessions: [ExerciseSession]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Análisis").font(.headline)
            ForEach(insights(sessions)) { insight in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: insight.icon)
                        .foregroundStyle(insight.color)
                        .frame(width: 18)
                    Text(insight.text)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func insights(_ sessions: [ExerciseSession]) -> [Insight] {
        guard let first = sessions.first, let last = sessions.last else {
            return [Insight(icon: "info.circle", color: .secondary, text: "Aún no has hecho este ejercicio en un entreno terminado.")]
        }
        var result: [Insight] = []
        let from = Fmt.shortDate(first.date), to = Fmt.shortDate(last.date)

        // Mejor serie (más peso; si empatan, más reps)
        let allSets = sessions.flatMap { session in session.sets.map { (set: $0, date: session.date) } }
        if let best = allSets.max(by: { $0.set.weight != $1.set.weight ? $0.set.weight < $1.set.weight : $0.set.reps < $1.set.reps }) {
            result.append(Insight(icon: "trophy", color: .orange,
                                  text: "Tu mejor serie: \(Fmt.weight(best.set.weight)) kg × \(best.set.reps) (\(Fmt.shortDate(best.date)))."))
        }

        guard sessions.count >= 2 else {
            result.append(Insight(icon: "info.circle", color: .secondary,
                                  text: "Lo has hecho 1 día (\(from)). Hazlo otro día para ver tu evolución."))
            return result
        }

        result.append(Insight(icon: "calendar", color: .secondary,
                              text: "\(sessions.count) días entre el \(from) y el \(to)."))

        let w = Trend(first: first.maxWeight, last: last.maxWeight)
        let verb = w == .up ? "ha subido" : w == .down ? "ha bajado" : "se mantiene"
        result.append(Insight(icon: w.icon, color: w.color,
                              text: "El peso máximo \(verb): de \(ProgressMath.kg(first.maxWeight)) a \(ProgressMath.kg(last.maxWeight)) (\(ProgressMath.percent(first.maxWeight, last.maxWeight)))."))

        let r = Trend(first: first.oneRepMax, last: last.oneRepMax)
        result.append(Insight(icon: "bolt", color: r.color,
                              text: "1RM estimado: \(ProgressMath.kg(first.oneRepMax.rounded())) → \(ProgressMath.kg(last.oneRepMax.rounded()))."))

        let previous = sessions[sessions.count - 2]
        let p = Trend(first: previous.oneRepMax, last: last.oneRepMax)
        let vsPrevious = p == .up ? "mejor que" : p == .down ? "algo por debajo de" : "igual que"
        result.append(Insight(icon: p.icon, color: p.color,
                              text: "El último día (\(to)) fue \(vsPrevious) el anterior (\(Fmt.shortDate(previous.date)))."))

        // Estancado: mismo peso máximo en los 3 últimos días
        if sessions.count >= 3 {
            let lastThree = sessions.suffix(3).map(\.maxWeight)
            if Set(lastThree).count == 1, last.avgReps >= 8 {
                result.append(Insight(icon: "lightbulb", color: .yellow,
                                      text: "Llevas 3 días con \(ProgressMath.kg(last.maxWeight)). Si te sale bien la técnica, prueba a subir un poco el peso."))
            }
        }
        return result
    }

    // MARK: Historial

    private func historyRow(_ session: ExerciseSession) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Fmt.shortDate(session.date)).font(.subheadline.weight(.semibold))
                Text("· \(session.gym?.name ?? "Sin gimnasio")")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Text(metric.format(metric.value(session)))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(accent.color)
            }
            Text(session.setsText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 10)
    }
}
