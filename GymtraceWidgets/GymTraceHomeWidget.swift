import SwiftUI
import WidgetKit

// ============================================================
// Widget de inicio: objetivo semanal y racha
// ============================================================

struct WeeklyEntry: TimelineEntry {
    let date: Date
    let weekDays: Int
    let goal: Int
    let streak: Int
    let accent: String
    let lastName: String?
    let lastDate: Date?
    let hasData: Bool

    static let sample = WeeklyEntry(date: .now, weekDays: 3, goal: 5, streak: 4, accent: "rosa",
                                    lastName: "Pierna", lastDate: .now, hasData: true)
}

struct WeeklyProvider: TimelineProvider {
    private let appGroup = "group.com.ElenaSerrano.Gymtrace"

    func placeholder(in context: Context) -> WeeklyEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (WeeklyEntry) -> Void) {
        completion(context.isPreview ? .sample : load())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeeklyEntry>) -> Void) {
        // La app avisa al widget cuando cambian los datos; además se refresca cada pocas horas
        let next = Calendar.current.date(byAdding: .hour, value: 3, to: .now) ?? .now
        completion(Timeline(entries: [load()], policy: .after(next)))
    }

    private func load() -> WeeklyEntry {
        let d = UserDefaults(suiteName: appGroup)
        let hasData = d?.object(forKey: "updatedAt") != nil
        return WeeklyEntry(date: .now,
                           weekDays: d?.integer(forKey: "weekDays") ?? 0,
                           goal: max(1, d?.integer(forKey: "weeklyGoal") ?? 4),
                           streak: d?.integer(forKey: "streakWeeks") ?? 0,
                           accent: d?.string(forKey: "accent") ?? "rosa",
                           lastName: d?.string(forKey: "lastWorkoutName"),
                           lastDate: d?.object(forKey: "lastWorkoutDate") as? Date,
                           hasData: hasData)
    }
}

struct WeeklyGoalWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WeeklyEntry

    private var accent: Color { liveAccentColor(entry.accent) }
    private var done: Bool { entry.weekDays >= entry.goal }
    private var progress: Double { min(1, Double(entry.weekDays) / Double(entry.goal)) }

    var body: some View {
        Group {
            if !entry.hasData {
                VStack(spacing: 6) {
                    Image(systemName: "dumbbell.fill").font(.title2).foregroundStyle(accent)
                    Text("Abre GymTrace").font(.caption.weight(.semibold))
                }
            } else if family == .systemMedium {
                HStack(spacing: 16) {
                    ring
                    VStack(alignment: .leading, spacing: 6) {
                        streakLabel
                        if let name = entry.lastName, let date = entry.lastDate {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Último entreno").font(.caption2).foregroundStyle(.secondary)
                                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(date, format: .dateTime.day().month(.abbreviated))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "dumbbell.fill").foregroundStyle(accent)
                        Spacer()
                        streakLabel
                    }
                    .font(.caption.weight(.semibold))
                    Spacer(minLength: 0)
                    Text("\(entry.weekDays)/\(entry.goal)")
                        .font(.system(size: 34, weight: .heavy).monospacedDigit())
                        .foregroundStyle(done ? accent : .primary)
                    Text(done ? "¡Objetivo cumplido!" : "días esta semana")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ProgressView(value: progress).tint(accent)
                }
            }
        }
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(accent.opacity(0.18), lineWidth: 10)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(accent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(entry.weekDays)/\(entry.goal)")
                    .font(.title3.weight(.heavy).monospacedDigit())
                Text("días").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(width: 92, height: 92)
    }

    private var streakLabel: some View {
        Label(entry.streak == 1 ? "1 semana" : "\(entry.streak) semanas", systemImage: "flame.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(entry.streak > 0 ? Color.orange : Color.secondary)
    }
}

struct GymTraceHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GymTraceObjetivoSemanal", provider: WeeklyProvider()) { entry in
            WeeklyGoalWidgetView(entry: entry)
        }
        .configurationDisplayName("Objetivo semanal")
        .description("Días entrenados esta semana y tu racha.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
