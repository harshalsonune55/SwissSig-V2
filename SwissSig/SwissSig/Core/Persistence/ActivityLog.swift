import Combine
import Foundation

/// Per-day tally of how many stories the reader acted on, which drives the pixel chart
/// and rank on the profile screen. Stored as `yyyy-MM-dd` → count so it stays tiny and
/// survives relaunches.
@MainActor
final class ActivityLog: ObservableObject {
    @Published private(set) var countsByDay: [String: Int] = [:]

    private let defaults: UserDefaults
    private let storageKey = "activityCountsByDay"
    /// Days older than this are dropped; the chart never shows more than a year.
    private let retentionDays = 400

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        countsByDay = defaults.dictionary(forKey: storageKey) as? [String: Int] ?? [:]
    }

    /// One swipe — like, dislike or skip — is one unit of activity.
    func record(on date: Date = Date()) {
        let key = Self.dayFormatter.string(from: date)
        countsByDay[key, default: 0] += 1
        prune()
        defaults.set(countsByDay, forKey: storageKey)
    }

    func reset() {
        countsByDay = [:]
        defaults.removeObject(forKey: storageKey)
    }

    var total: Int {
        countsByDay.values.reduce(0, +)
    }

    func count(for date: Date) -> Int {
        countsByDay[Self.dayFormatter.string(from: date)] ?? 0
    }

    /// Consecutive days with at least one swipe, counting back from today. A gap today
    /// alone doesn't break it — the streak is still alive until yesterday lapses too.
    var currentStreak: Int {
        let calendar = Calendar.current
        var streak = 0
        var day = Date()

        if count(for: day) == 0 {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }

        while count(for: day) > 0 {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return streak
    }

    /// Most swipes recorded in any single day, used to scale the chart's colour ramp.
    var busiestDay: Int {
        countsByDay.values.max() ?? 0
    }

    private func prune() {
        guard countsByDay.count > retentionDays else { return }
        let cutoff = Calendar.current.date(byAdding: .day, value: -retentionDays, to: Date())
        guard let cutoff else { return }
        let cutoffKey = Self.dayFormatter.string(from: cutoff)
        countsByDay = countsByDay.filter { $0.key >= cutoffKey }
    }
}
