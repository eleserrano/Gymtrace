import SwiftUI

// ============================================================
// Calendario de entrenos: días entrenados marcados; al tocar un día se ven sus entrenos
// ============================================================

struct WorkoutCalendarGrid: View {
    /// Entrenos terminados
    let workouts: [Workout]
    @Binding var month: Date
    @Binding var selectedDay: Date?

    private let cal = Fmt.calendar
    private let weekdays = ["L", "M", "X", "J", "V", "S", "D"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    private var firstOfMonth: Date {
        cal.date(from: cal.dateComponents([.year, .month], from: month)) ?? month
    }

    /// Huecos antes del día 1 (la semana empieza en lunes)
    private var leadingBlanks: Int {
        (cal.component(.weekday, from: firstOfMonth) - cal.firstWeekday + 7) % 7
    }

    private var daysInMonth: Int {
        cal.range(of: .day, in: .month, for: firstOfMonth)?.count ?? 30
    }

    /// Nº de entrenos por día de este mes
    private var countsByDay: [Date: Int] {
        var counts: [Date: Int] = [:]
        for w in workouts where cal.isDate(w.startedAt, equalTo: firstOfMonth, toGranularity: .month) {
            counts[cal.startOfDay(for: w.startedAt), default: 0] += 1
        }
        return counts
    }

    private var isCurrentMonth: Bool {
        cal.isDate(firstOfMonth, equalTo: .now, toGranularity: .month)
    }

    private var monthTitle: String {
        let text = firstOfMonth.formatted(.dateTime.month(.wide).year().locale(Fmt.spanish))
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    var body: some View {
        let counts = countsByDay
        let total = counts.values.reduce(0, +)

        VStack(spacing: 12) {
            // Cabecera: mes y flechas
            HStack {
                Button {
                    changeMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 36, height: 32)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)

                Spacer()
                VStack(spacing: 1) {
                    Text(monthTitle)
                        .font(.headline)
                    Text(total == 1 ? "1 entreno" : "\(total) entrenos")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Button {
                    changeMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.body.weight(.semibold))
                        .frame(width: 36, height: 32)
                }
                .buttonStyle(.plain)
                .foregroundStyle(isCurrentMonth ? AnyShapeStyle(Color.secondary.opacity(0.4)) : AnyShapeStyle(TintShapeStyle()))
                .disabled(isCurrentMonth)
            }

            // Días de la semana
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(weekdays, id: \.self) { day in
                    Text(day)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            // Días del mes
            LazyVGrid(columns: columns, spacing: 6) {
                // Huecos con números negativos para no repetir identificadores con los días
                ForEach(Array((-leadingBlanks)..<0), id: \.self) { _ in
                    Color.clear.frame(height: 38)
                }
                ForEach(1...daysInMonth, id: \.self) { day in
                    let date = cal.date(byAdding: .day, value: day - 1, to: firstOfMonth) ?? firstOfMonth
                    dayCell(day: day, date: date, count: counts[cal.startOfDay(for: date)] ?? 0)
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 30).onEnded { value in
                if value.translation.width < -40 { changeMonth(by: 1) }
                if value.translation.width > 40 { changeMonth(by: -1) }
            }
        )
    }

    private func dayCell(day: Int, date: Date, count: Int) -> some View {
        let isSelected = selectedDay.map { cal.isDate($0, inSameDayAs: date) } ?? false
        let isToday = cal.isDateInToday(date)
        let isFuture = date > .now && !isToday
        let trained = count > 0

        return Button {
            withAnimation(.snappy) {
                selectedDay = isSelected ? nil : date
            }
        } label: {
            ZStack {
                if trained {
                    Circle().fill(.tint)
                } else if isToday {
                    Circle().stroke(.tint, lineWidth: 1.5)
                }
                if isSelected {
                    Circle()
                        .stroke(Color.primary, lineWidth: 2)
                        .padding(-3)
                }
                Text("\(day)")
                    .font(.subheadline.weight(trained || isToday ? .bold : .regular).monospacedDigit())
                    .foregroundStyle(trained ? Color.white : (isFuture ? Color.secondary.opacity(0.5) : Color.primary))
                if count > 1 {
                    // Más de un entreno ese día
                    Text("\(count)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(3)
                        .background(Circle().fill(Color.orange))
                        .offset(x: 13, y: -13)
                }
            }
            .frame(width: 34, height: 34)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
    }

    private func changeMonth(by value: Int) {
        guard let new = cal.date(byAdding: .month, value: value, to: firstOfMonth) else { return }
        if value > 0 && new > .now { return }
        withAnimation(.snappy) {
            month = new
            selectedDay = nil
        }
    }
}
