import Foundation
import HealthKit

/// Reads today's activity + last night's sleep from HealthKit.
///
/// Returns percent-of-target values 0.0...1.0 so they plug directly into
/// `AvaState.stats[.fitness]` and `.rest`.
///
/// Targets:
/// - **Fitness**: HealthKit's Activity Summary "Move" ring progress (user's own
///   calorie goal). Blended with Exercise-minutes ring when available.
/// - **Rest**: total asleep hours last night / 8h target.
@MainActor
final class HealthKitProvider {
    private let store = HKHealthStore()

    /// Types we read. Kept minimal for V1 — everything else lives on the relay.
    private var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [
            HKObjectType.activitySummaryType(),
            HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!,
        ]
        if let steps = HKObjectType.quantityType(forIdentifier: .stepCount) {
            types.insert(steps)
        }
        if let activeCal = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) {
            types.insert(activeCal)
        }
        if let exerciseMin = HKObjectType.quantityType(forIdentifier: .appleExerciseTime) {
            types.insert(exerciseMin)
        }
        return types
    }

    /// Whether HealthKit is available on this device. watchOS simulators can
    /// report false for some data types but the API itself is present.
    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Ask the user for read permission. Safe to call repeatedly.
    func requestAuthorization() async throws {
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: [], read: readTypes)
    }

    /// Fetch today's fitness progress (0.0...1.0). Average of available rings.
    /// Falls back to 0 if HealthKit has no data yet (simulator fresh install).
    func fitnessProgress() async -> Double {
        guard isAvailable else { return 0 }
        let summary = await activitySummaryForToday()
        guard let summary else { return 0 }

        let moveGoal = summary.activeEnergyBurnedGoal.doubleValue(for: .kilocalorie())
        let move = summary.activeEnergyBurned.doubleValue(for: .kilocalorie())
        let moveProgress = moveGoal > 0 ? min(1.0, move / moveGoal) : 0

        // exerciseTimeGoal was made optional in iOS 16 when per-day Move-only
        // goals became a thing. Unwrap defensively.
        let exerciseGoalMin = summary.exerciseTimeGoal?.doubleValue(for: .minute()) ?? 0
        let exerciseMin = summary.appleExerciseTime.doubleValue(for: .minute())
        let exerciseProgress = exerciseGoalMin > 0 ? min(1.0, exerciseMin / exerciseGoalMin) : 0

        // Blend — move ring weighted more (users prioritize it).
        // If exercise goal isn't set, fall back to move alone.
        if exerciseGoalMin > 0 {
            return moveProgress * 0.65 + exerciseProgress * 0.35
        }
        return moveProgress
    }

    /// Hours asleep last night / 8h target, clamped to 1.0.
    /// Looks at the most recent sleep session that ended within the last 16h.
    func restProgress(targetHours: Double = 8) async -> Double {
        guard isAvailable,
              let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis)
        else { return 0 }

        let now = Date()
        let startWindow = now.addingTimeInterval(-60 * 60 * 20) // 20h lookback
        let predicate = HKQuery.predicateForSamples(withStart: startWindow, end: now)

        do {
            let samples = try await querySleepSamples(type: sleepType, predicate: predicate)
            let asleepValues = Set([
                HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
                HKCategoryValueSleepAnalysis.asleepCore.rawValue,
                HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
                HKCategoryValueSleepAnalysis.asleepREM.rawValue,
            ])

            let totalSeconds = samples
                .filter { asleepValues.contains($0.value) }
                .map { $0.endDate.timeIntervalSince($0.startDate) }
                .reduce(0, +)

            let hours = totalSeconds / 3600
            return min(1.0, hours / targetHours)
        } catch {
            return 0
        }
    }

    // MARK: - Internals

    private func activitySummaryForToday() async -> HKActivitySummary? {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        // HKQuery.predicate(forActivitySummariesBetweenStart:end:) requires the
        // date components to carry a calendar reference or it throws at runtime.
        var components = calendar.dateComponents([.year, .month, .day], from: start)
        components.calendar = calendar
        let predicate = HKQuery.predicate(forActivitySummariesBetweenStart: components, end: components)

        return await withCheckedContinuation { cont in
            let query = HKActivitySummaryQuery(predicate: predicate) { _, results, _ in
                cont.resume(returning: results?.first)
            }
            store.execute(query)
        }
    }

    private func querySleepSamples(type: HKCategoryType, predicate: NSPredicate) async throws -> [HKCategorySample] {
        try await withCheckedThrowingContinuation { cont in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume(returning: (samples as? [HKCategorySample]) ?? [])
                }
            }
            store.execute(query)
        }
    }
}
