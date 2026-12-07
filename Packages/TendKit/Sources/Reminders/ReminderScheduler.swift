import Domain
import Foundation
import UserNotifications

/// Local notifications for habit reminders. Nothing leaves the device.
public protocol ReminderScheduler: Sendable {
    func requestPermission() async -> Bool
    /// Replaces every scheduled reminder with one set built from `habits`.
    func reschedule(for habits: [Habit]) async
}

/// The notification requests a habit needs. Pure, so the rules are unit-testable.
public enum ReminderPlan {
    public struct Request: Hashable, Sendable {
        public var identifier: String
        public var weekday: Weekday?
        public var hour: Int
        public var minute: Int
        public var title: String
    }

    public static let identifierPrefix = "habit-reminder."

    public static func requests(for habits: [Habit]) -> [Request] {
        habits.filter { !$0.isArchived }.flatMap { habit -> [Request] in
            guard let time = habit.reminder else { return [] }
            let base = identifierPrefix + habit.id.uuidString
            switch habit.schedule {
            case .daily, .timesPerWeek:
                return [Request(identifier: base, weekday: nil, hour: time.hour, minute: time.minute, title: habit.name)]
            case .weekdays(let days):
                return days.sorted().map {
                    Request(identifier: "\(base).\($0.rawValue)", weekday: $0, hour: time.hour, minute: time.minute, title: habit.name)
                }
            }
        }
    }
}

public struct NotificationReminderScheduler: ReminderScheduler {
    public init() {}

    public func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    public func reschedule(for habits: [Habit]) async {
        let center = UNUserNotificationCenter.current()
        let existing = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(ReminderPlan.identifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: existing)

        for request in ReminderPlan.requests(for: habits) {
            let content = UNMutableNotificationContent()
            content.title = request.title
            content.body = "Tap to check it off in Tend."
            content.sound = .default
            var components = DateComponents(hour: request.hour, minute: request.minute)
            components.weekday = request.weekday?.rawValue
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            try? await center.add(UNNotificationRequest(identifier: request.identifier, content: content, trigger: trigger))
        }
    }
}

public struct NoReminderScheduler: ReminderScheduler {
    public init() {}
    public func requestPermission() async -> Bool { true }
    public func reschedule(for habits: [Habit]) async {}
}
