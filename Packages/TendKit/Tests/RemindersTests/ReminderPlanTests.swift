import Domain
import Testing
@testable import Reminders

@Suite("Reminder plan")
struct ReminderPlanTests {
    let start = LocalDay(year: 2026, month: 12, day: 1)

    @Test func dailyHabitsGetOneRepeatingReminder() {
        let habit = Habit(name: "Read", symbol: "book", color: .tangerine, reminder: ReminderTime(hour: 21, minute: 30), startDay: start)
        let requests = ReminderPlan.requests(for: [habit])
        #expect(requests.count == 1)
        #expect(requests[0].weekday == nil)
        #expect(requests[0].hour == 21 && requests[0].minute == 30)
        #expect(requests[0].identifier.hasPrefix(ReminderPlan.identifierPrefix))
    }

    @Test func weekdayHabitsGetOnePerDueDay() {
        let habit = Habit(name: "Gym", symbol: "dumbbell", color: .berry, schedule: .weekdays([.friday, .monday]), reminder: ReminderTime(hour: 7, minute: 0), startDay: start)
        let requests = ReminderPlan.requests(for: [habit])
        #expect(requests.map(\.weekday) == [.monday, .friday])
        #expect(Set(requests.map(\.identifier)).count == 2)
    }

    @Test func noReminderOrArchivedMeansNothing() {
        var archived = Habit(name: "Old", symbol: "book", color: .slate, reminder: ReminderTime(hour: 8, minute: 0), startDay: start)
        archived.isArchived = true
        let silent = Habit(name: "Quiet", symbol: "book", color: .slate, startDay: start)
        #expect(ReminderPlan.requests(for: [archived, silent]).isEmpty)
    }
}
