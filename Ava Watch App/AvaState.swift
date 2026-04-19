import SwiftUI

// MARK: - Core Stats

/// The four gauges shown in the HUD. Each is derived from real integrations
/// (see PLAN.md §2). Values are 0.0...1.0 where 1.0 means "at or above today's goal".
enum CoreStat: String, CaseIterable, Identifiable {
    case nutrition   // how close to your daily calorie target (MacroFactor/MFP)
    case fitness     // steps + active calories + workout minutes (HealthKit)
    case focus       // GitHub events + Notion edits + non-meeting time
    case rest        // last night's sleep vs target (HealthKit)

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .nutrition: "NU"
        case .fitness:   "FI"
        case .focus:     "FO"
        case .rest:      "RE"
        }
    }

    var displayName: String {
        switch self {
        case .nutrition: "Nutrition"
        case .fitness:   "Fitness"
        case .focus:     "Focus"
        case .rest:      "Rest"
        }
    }

    /// Sub-label shown on the detail view — describes what drives this stat.
    var detailDescription: String {
        switch self {
        case .nutrition: "Daily calories vs target"
        case .fitness:   "Steps · active cal · workouts"
        case .focus:     "Code · tasks · deep work"
        case .rest:      "Sleep vs target"
        }
    }

    var color: Color {
        switch self {
        case .nutrition: .orange
        case .fitness:   .green
        case .focus:     .cyan
        case .rest:      .purple
        }
    }

    var iconName: String {
        switch self {
        case .nutrition: "fork.knife"
        case .fitness:   "figure.run"
        case .focus:     "brain.head.profile"
        case .rest:      "moon.fill"
        }
    }
}

// MARK: - Ava State

/// Top-level observable state for the Watch UI. Seeded with placeholder values
/// for now; Step 2 (HealthKit) and the relay will replace these with live data.
@MainActor @Observable
final class AvaState {
    /// Display name (user-given).
    var name: String = "Ava"

    /// Consecutive days where *all four* stats hit their minimum threshold.
    /// Replaces the old age/evolution concept — see PLAN.md §2.
    var streakDays: Int = 0

    /// Core stats, each 0.0 ... 1.0 (where 1.0 = at/above today's goal).
    ///
    /// Initial values assume you just opened the app at the start of a new day:
    /// rest is full (last night's sleep is the most recent data we have), and
    /// the "earned today" stats (fitness/focus) start at zero. Nutrition starts
    /// mid \u2014 she doesn't know what you've eaten yet. HealthKit will overwrite
    /// fitness + rest as soon as auth lands.
    var stats: [CoreStat: Double] = [
        .nutrition: 0.5,
        .fitness:   0.0,
        .focus:     0.0,
        .rest:      1.0,
    ]

    func value(for stat: CoreStat) -> Double {
        stats[stat] ?? 0
    }

    /// Lowest of the four gauges. Used by the animation selector to pick
    /// an appropriate mood loop.
    var lowestStat: (stat: CoreStat, value: Double) {
        let pair = stats.min(by: { $0.value < $1.value }) ?? (.nutrition, 0)
        return (pair.key, pair.value)
    }

    /// Count of stats below the "warning" threshold.
    func countBelow(_ threshold: Double) -> Int {
        stats.values.filter { $0 < threshold }.count
    }
}
