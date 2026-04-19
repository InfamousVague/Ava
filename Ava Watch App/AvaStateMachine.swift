import Foundation

extension AvaState {
    /// Threshold below which a stat is considered "critical" (triggers low-energy moods).
    static let criticalThreshold: Double = 0.3
    /// Threshold below which a stat is considered "warning".
    static let warningThreshold: Double = 0.5
    /// Threshold a stat must reach to count toward the daily streak.
    static let streakMinimum: Double = 0.6

    /// Picks the best idle animation for the current stat state. Used by the
    /// animator whenever a reactive gesture isn't in flight.
    ///
    /// Priority (first match wins):
    ///   1. Two+ stats critical          → crying/sad/grumpy
    ///   2. Rest critical                → sleeping (<0.2) / tired / yawning
    ///   3. Any single stat critical     → mood aligned with that stat
    ///   4. Any stat warning             → mild version of the above
    ///   5. Streak ≥ 7 and all ≥ 0.75    → happy / excited / laughing
    ///   6. All ≥ 0.75                   → happy
    ///   7. Otherwise                    → idle
    var idleAnimation: AvaAnimation {
        let low = lowestStat
        let lowCount = countBelow(Self.criticalThreshold)
        let avg = stats.values.reduce(0, +) / Double(stats.count)

        if lowCount >= 2 {
            return randomFrom(.crying, .sad, .grumpy)
        }

        if low.value < Self.criticalThreshold {
            switch low.stat {
            case .rest:
                if low.value < 0.15 { return .sleeping }
                return randomFrom(.tired, .yawning)
            case .nutrition:
                return randomFrom(.grumpy, .bored)
            case .fitness:
                return randomFrom(.bored, .sad)
            case .focus:
                return randomFrom(.confused, .bored)
            }
        }

        if low.value < Self.warningThreshold {
            switch low.stat {
            case .rest:      return .yawning
            case .nutrition: return .bored
            case .fitness:   return .bored
            case .focus:     return .confused
            }
        }

        if streakDays >= 7 && avg >= 0.75 {
            return randomFrom(.happy, .excited, .laughing)
        }

        if avg >= 0.75 {
            return .happy
        }

        return .idle
    }

    /// Replace the current stat values by reading live data from HealthKit.
    /// Non-HealthKit stats (Nutrition, Focus) are left untouched — they'll be
    /// populated by the relay once those integrations land.
    func refreshFromHealthKit(_ provider: HealthKitProvider) async {
        let fitness = await provider.fitnessProgress()
        let rest = await provider.restProgress()
        stats[.fitness] = fitness
        stats[.rest] = rest
    }

    // MARK: - Helpers

    private func randomFrom(_ options: AvaAnimation...) -> AvaAnimation {
        options.randomElement() ?? .idle
    }
}
