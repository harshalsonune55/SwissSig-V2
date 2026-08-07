import SwiftUI

/// Contribution-graph style view of reading activity: one pixel per day, a column per
/// week, brightness scaled to how much the reader swiped that day.
struct ActivityPixelChart: View {
    let countsByDay: [String: Int]
    let busiestDay: Int
    var weeks: Int = 17

    private let cell: CGFloat = 13
    private let spacing: CGFloat = 3

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Weeks run left to right, days top to bottom, so the newest column is on
            // the right — the same reading order as a contribution graph.
            HStack(alignment: .top, spacing: spacing) {
                ForEach(columns, id: \.id) { column in
                    VStack(spacing: spacing) {
                        ForEach(column.days, id: \.self) { day in
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(color(for: day))
                                .frame(width: cell, height: cell)
                                .opacity(day == nil ? 0 : 1)
                        }
                    }
                }
            }

            HStack(spacing: 6) {
                Text("Less")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.textTertiary)
                ForEach(0..<5) { level in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(levelColor(level))
                        .frame(width: 11, height: 11)
                }
                Text("More")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.textTertiary)
            }
        }
    }

    private struct Column: Identifiable {
        let id: Int
        /// Seven slots; nil marks a day past today so the last column isn't padded out
        /// with fake empties.
        let days: [Date?]
    }

    /// Builds the grid back from the most recent Sunday so rows line up by weekday.
    private var columns: [Column] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let weekdayOffset = calendar.component(.weekday, from: today) - 1
        guard let lastColumnStart = calendar.date(byAdding: .day, value: -weekdayOffset, to: today) else { return [] }

        return (0..<weeks).reversed().compactMap { weekBack -> Column? in
            guard let weekStart = calendar.date(byAdding: .day, value: -7 * weekBack, to: lastColumnStart) else { return nil }
            let days: [Date?] = (0..<7).map { dayOffset in
                guard let day = calendar.date(byAdding: .day, value: dayOffset, to: weekStart) else { return nil }
                return day > today ? nil : day
            }
            return Column(id: weeks - weekBack, days: days)
        }
    }

    private func color(for day: Date?) -> Color {
        guard let day else { return .clear }
        let count = countsByDay[Self.dayFormatter.string(from: day)] ?? 0
        return levelColor(level(for: count))
    }

    /// Buckets a day's count into one of five steps, scaled against the reader's own
    /// busiest day so the chart stays legible whether they swipe 5 or 500 a day.
    private func level(for count: Int) -> Int {
        guard count > 0 else { return 0 }
        let ceiling = max(busiestDay, 4)
        let ratio = Double(count) / Double(ceiling)
        switch ratio {
        case ..<0.25: return 1
        case ..<0.5: return 2
        case ..<0.75: return 3
        default: return 4
        }
    }

    private func levelColor(_ level: Int) -> Color {
        switch level {
        case 1: return Color(hex: 0x1E4D2B)
        case 2: return Color(hex: 0x2C7A3F)
        case 3: return Color(hex: 0x3BAF57)
        case 4: return AppTheme.signalGood
        default: return Color.white.opacity(0.08)
        }
    }
}

#Preview {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    var counts: [String: Int] = [:]
    for offset in 0..<80 where offset % 3 != 0 {
        let day = Calendar.current.date(byAdding: .day, value: -offset, to: Date())!
        counts[formatter.string(from: day)] = Int.random(in: 1...20)
    }
    return ActivityPixelChart(countsByDay: counts, busiestDay: 20)
        .padding()
        .background(Color.black)
}
