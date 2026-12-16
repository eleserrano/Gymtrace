import ActivityKit
import SwiftUI
import WidgetKit

// ============================================================
// Widget de GymTrace: entreno en curso en la pantalla de bloqueo y en la Dynamic Island.
// Muestra el ejercicio que estás haciendo, la serie que toca y el tiempo total.
// ============================================================

@main
struct GymtraceWidgetsBundle: WidgetBundle {
    var body: some Widget {
        GymTraceHomeWidget()      // widget de inicio: objetivo semanal y racha
        GymTraceLiveActivity()    // entreno en curso en la pantalla de bloqueo
    }
}

struct GymTraceLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenWorkoutView(context: context)
                .activitySystemActionForegroundColor(liveAccentColor(context.attributes.accent))
        } dynamicIsland: { context in
            let accent = liveAccentColor(context.attributes.accent)
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "dumbbell.fill")
                            .foregroundStyle(accent)
                        Text(state.exerciseName.isEmpty ? context.attributes.name : state.exerciseName)
                            .font(.headline)
                            .lineLimit(1)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.attributes.startedAt, style: .timer)
                        .font(.headline.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(currentLine(state))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(accent)
                            .lineLimit(1)
                        Spacer()
                        Label("\(state.completedSets)/\(state.totalSets)", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: state.allDone ? "checkmark.circle.fill" : "dumbbell.fill")
                    .foregroundStyle(accent)
            } compactTrailing: {
                Text(context.attributes.startedAt, style: .timer)
                    .monospacedDigit()
                    .frame(width: 52)
            } minimal: {
                Image(systemName: "dumbbell.fill")
                    .foregroundStyle(accent)
            }
            .keylineTint(accent)
        }
    }
}

/// Texto de la serie que toca
private func currentLine(_ state: WorkoutActivityAttributes.ContentState) -> String {
    if state.allDone { return "¡Todas las series hechas!" }
    if state.exerciseName.isEmpty { return "Añade tu primer ejercicio" }
    if state.exerciseSets == 0 { return "Añade una serie" }
    return state.setLine
}

/// Lo que se ve en la pantalla de bloqueo
struct LockScreenWorkoutView: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>

    var body: some View {
        let accent = liveAccentColor(context.attributes.accent)
        let state = context.state
        VStack(alignment: .leading, spacing: 10) {
            // Cabecera: entreno y tiempo total
            HStack(spacing: 6) {
                Image(systemName: "dumbbell.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(accent)
                Text(context.attributes.name)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Text("· \(context.attributes.gymName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(context.attributes.startedAt, style: .timer)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 64, alignment: .trailing)
            }

            // Ejercicio en curso
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(state.allDone ? "Entreno completado" : (state.exerciseName.isEmpty ? "Entreno en curso" : state.exerciseName))
                        .font(.title3.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(currentLine(state))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                // Progreso de series
                ZStack {
                    Circle()
                        .stroke(accent.opacity(0.2), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: state.totalSets > 0 ? Double(state.completedSets) / Double(state.totalSets) : 0)
                        .stroke(accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(state.completedSets)/\(state.totalSets)")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .minimumScaleFactor(0.6)
                        .padding(4)
                }
                .frame(width: 46, height: 46)
            }
        }
        .padding(16)
    }
}
