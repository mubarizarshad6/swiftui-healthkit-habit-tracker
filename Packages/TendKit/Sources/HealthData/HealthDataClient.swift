import Domain
import Foundation

/// Daily totals from Apple Health. The app depends on this protocol, never on HealthKit directly.
public protocol HealthDataClient: Sendable {
    /// False on devices without Apple Health (for example iPad).
    var isAvailable: Bool { get }
    /// Asks for read access. HealthKit never reveals whether read access was granted, so callers
    /// treat "no data" and "no access" the same way and keep a manual fallback.
    func requestAuthorization(for metrics: Set<HealthMetric>) async throws
    /// One total per day for `metric`, from `start` through `end` in `calendar`. Days with no data are absent.
    func dailyTotals(_ metric: HealthMetric, from start: LocalDay, to end: LocalDay, calendar: Calendar) async throws -> [LocalDay: Double]
}

/// Sleep is recorded as overlapping intervals from several sources (an Apple Watch and the phone
/// often both log the same night). Counting each sample would double the hours, so intervals are
/// merged first, then each merged block is credited to the day it ended: last night's sleep counts
/// for today, which is how people talk about it.
public enum SleepMath {
    public static func merged(_ intervals: [DateInterval]) -> [DateInterval] {
        let sorted = intervals.filter { $0.duration > 0 }.sorted { $0.start < $1.start }
        var result: [DateInterval] = []
        for interval in sorted {
            if let last = result.last, interval.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                result.append(interval)
            }
        }
        return result
    }

    public static func hoursByWakeDay(_ intervals: [DateInterval], calendar: Calendar) -> [LocalDay: Double] {
        var hours: [LocalDay: Double] = [:]
        for block in merged(intervals) {
            hours[LocalDay(block.end, calendar: calendar), default: 0] += block.duration / 3600
        }
        return hours
    }
}

/// Believable, repeatable numbers for demo mode and screenshots. The same day always gets the same value.
public struct DemoHealthDataClient: HealthDataClient {
    /// The day treated as "today": values for it are a partial day.
    public var today: LocalDay

    public init(today: LocalDay) { self.today = today }

    public var isAvailable: Bool { true }

    public func requestAuthorization(for metrics: Set<HealthMetric>) async throws {}

    public func dailyTotals(_ metric: HealthMetric, from start: LocalDay, to end: LocalDay, calendar: Calendar) async throws -> [LocalDay: Double] {
        var result: [LocalDay: Double] = [:]
        for day in start.through(min(end, today)) {
            result[day] = value(metric, on: day)
        }
        return result
    }

    public func value(_ metric: HealthMetric, on day: LocalDay) -> Double {
        let noise = Self.noise(day.dayNumber, salt: metric.rawValue.hashValueStable)
        let weekend = day.weekday == .saturday || day.weekday == .sunday
        let full: Double = switch metric {
        case .steps: (weekend ? 9500 : 7200) + noise * 4200
        case .exerciseMinutes: (weekend ? 45 : 24) + noise * 26
        case .activeEnergy: (weekend ? 560 : 420) + noise * 220
        case .mindfulMinutes: noise < 0.25 ? 0 : 6 + noise * 10
        case .sleepHours: 6.3 + noise * 1.6
        }
        // Today is still in progress for activity; sleep is already done by morning.
        guard day == today, metric != .sleepHours else { return full.rounded(toPlaces: metric == .sleepHours ? 1 : 0) }
        return (full * 0.68).rounded()
    }

    /// A small deterministic hash in 0..<1, stable across launches (unlike `Hasher`).
    static func noise(_ seed: Int, salt: Int) -> Double {
        var x = UInt64(bitPattern: Int64(seed &* 2_654_435_761 &+ salt))
        x ^= x >> 33
        x = x &* 0xff51afd7ed558ccd
        x ^= x >> 33
        x = x &* 0xc4ceb9fe1a85ec53
        x ^= x >> 33
        return Double(x % 10_000) / 10_000
    }
}

extension String {
    /// FNV-1a. `hashValue` is randomized per launch, which would make demo data jump around.
    var hashValueStable: Int {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return Int(truncatingIfNeeded: hash)
    }
}

extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let factor = pow(10, Double(places))
        return (self * factor).rounded() / factor
    }
}
