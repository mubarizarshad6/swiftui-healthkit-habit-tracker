import Domain
import Foundation
import HealthKit

/// Reads daily totals from HealthKit. Read-only: Tend never writes health data.
/// `HKHealthStore` is documented as safe to use from any thread.
public final class HealthKitClient: HealthDataClient, @unchecked Sendable {
    private let store: HKHealthStore

    public init(store: HKHealthStore = HKHealthStore()) {
        self.store = store
    }

    public var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    public func requestAuthorization(for metrics: Set<HealthMetric>) async throws {
        guard isAvailable else { return }
        let types = Set(metrics.map(Self.objectType))
        try await store.requestAuthorization(toShare: [], read: types)
    }

    public func dailyTotals(_ metric: HealthMetric, from start: LocalDay, to end: LocalDay, calendar: Calendar) async throws -> [LocalDay: Double] {
        guard isAvailable, start <= end else { return [:] }
        switch metric {
        case .steps:
            return try await cumulative(.stepCount, unit: .count(), from: start, to: end, calendar: calendar)
        case .exerciseMinutes:
            return try await cumulative(.appleExerciseTime, unit: .minute(), from: start, to: end, calendar: calendar)
        case .activeEnergy:
            return try await cumulative(.activeEnergyBurned, unit: .kilocalorie(), from: start, to: end, calendar: calendar)
        case .mindfulMinutes:
            let samples = try await categorySamples(.mindfulSession, from: start.startDate(in: calendar), to: end.adding(days: 1).startDate(in: calendar))
            var minutes: [LocalDay: Double] = [:]
            for sample in samples {
                minutes[LocalDay(sample.startDate, calendar: calendar), default: 0] += sample.endDate.timeIntervalSince(sample.startDate) / 60
            }
            return minutes
        case .sleepHours:
            // A night that ends on `start` began the evening before.
            let from = start.startDate(in: calendar).addingTimeInterval(-12 * 3600)
            let to = end.adding(days: 1).startDate(in: calendar)
            let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
            let samples = try await categorySamples(.sleepAnalysis, from: from, to: to).filter { asleep.contains($0.value) }
            let intervals = samples.map { DateInterval(start: $0.startDate, end: $0.endDate) }
            return SleepMath.hoursByWakeDay(intervals, calendar: calendar).filter { $0.key >= start && $0.key <= end }
        }
    }

    private func cumulative(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, from start: LocalDay, to end: LocalDay, calendar: Calendar) async throws -> [LocalDay: Double] {
        let type = HKQuantityType(identifier)
        let startDate = start.startDate(in: calendar)
        let endDate = end.adding(days: 1).startDate(in: calendar)
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .cumulativeSum,
            anchorDate: startDate,
            intervalComponents: DateComponents(day: 1)
        )
        let collection = try await descriptor.result(for: store)
        var totals: [LocalDay: Double] = [:]
        for statistics in collection.statistics() {
            if let sum = statistics.sumQuantity() {
                totals[LocalDay(statistics.startDate, calendar: calendar)] = sum.doubleValue(for: unit)
            }
        }
        return totals
    }

    private func categorySamples(_ identifier: HKCategoryTypeIdentifier, from start: Date, to end: Date) async throws -> [HKCategorySample] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(identifier), predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await descriptor.result(for: store)
    }

    private static func objectType(_ metric: HealthMetric) -> HKObjectType {
        switch metric {
        case .steps: HKQuantityType(.stepCount)
        case .exerciseMinutes: HKQuantityType(.appleExerciseTime)
        case .activeEnergy: HKQuantityType(.activeEnergyBurned)
        case .mindfulMinutes: HKCategoryType(.mindfulSession)
        case .sleepHours: HKCategoryType(.sleepAnalysis)
        }
    }
}
