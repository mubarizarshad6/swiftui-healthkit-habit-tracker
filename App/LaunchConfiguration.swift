import Foundation
import SwiftUI


/// How this launch should run, from build settings and launch arguments.
///
/// - `-demo`: sample habits, sample Apple Health data and a simulated App Store.
///   Debug builds default to demo mode (`TEND_DEMO_MODE` in Debug.xcconfig).
/// - `-uiTesting`: an in-memory store and a fresh settings domain, so every UI test starts clean.
/// - `TEND_NOW` (ISO 8601) and `TEND_TIMEZONE`: pin the clock, for reproducible screenshots.
/// - `-darkMode`: force dark appearance.
struct LaunchConfiguration: Sendable {
    let isDemo: Bool
    let inMemory: Bool
    let colorScheme: ColorScheme?
    let calendar: Calendar
    let fixedNow: Date?

    init(processInfo: ProcessInfo = .processInfo, bundle: Bundle = .main) {
        let arguments = processInfo.arguments
        let environment = processInfo.environment
        let demoSetting = bundle.object(forInfoDictionaryKey: "TEND_DEMO_MODE") as? String
        isDemo = arguments.contains("-demo") || (demoSetting == "YES" && !arguments.contains("-live"))
        inMemory = arguments.contains("-uiTesting")
        colorScheme = arguments.contains("-darkMode") ? .dark : nil

        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = environment["TEND_TIMEZONE"].flatMap(TimeZone.init(identifier:)) ?? .current
        calendar.firstWeekday = 2
        self.calendar = calendar
        fixedNow = environment["TEND_NOW"].flatMap { ISO8601DateFormatter().date(from: $0) }
    }

    var now: @Sendable () -> Date {
        if let fixedNow { return { fixedNow } }
        return { .now }
    }

    /// Demo and UI-test runs keep their settings apart from real use.
    var defaults: UserDefaults {
        if inMemory {
            let name = "tend.uitests"
            UserDefaults().removePersistentDomain(forName: name)
            return UserDefaults(suiteName: name) ?? .standard
        }
        return UserDefaults(suiteName: "tend.demo") ?? .standard
    }
}
