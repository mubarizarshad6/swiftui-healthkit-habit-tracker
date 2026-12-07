// swift-tools-version: 6.0
import PackageDescription

// Each module has one job and depends only on what sits below it:
//
//   Domain            pure rules (days, schedules, streaks, insights), no Apple UI or storage frameworks
//   Persistence       SwiftData store behind HabitRepository
//   HealthData        HealthKit behind HealthDataClient
//   Purchases         StoreKit 2 behind PurchasesClient
//   Sync              Supabase auth and two-way sync behind small protocols
//   Reminders         local notifications
//   DesignSystem      colors, type and shared components
//   AppCore           dependency container and the app-wide model
//   *Feature          one module per screen
//   WidgetSupport     the widget's views and App Intent, shared by the app and the widget extension

let package = Package(
    name: "TendKit",
    platforms: [.iOS(.v18)],
    products: [
        .library(name: "AppFeature", targets: ["AppFeature"]),
        .library(name: "WidgetSupport", targets: ["WidgetSupport"]),
    ],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift", from: "2.20.0"),
    ],
    targets: [
        .target(name: "Domain"),
        .target(name: "Persistence", dependencies: ["Domain"]),
        .target(name: "HealthData", dependencies: ["Domain"]),
        .target(name: "Purchases", dependencies: ["Domain"]),
        .target(name: "Sync", dependencies: [
            "Domain", "Persistence",
            .product(name: "Supabase", package: "supabase-swift"),
        ]),
        .target(name: "Reminders", dependencies: ["Domain"]),
        .target(name: "DesignSystem", dependencies: ["Domain"]),
        .target(name: "AppCore", dependencies: [
            "Domain", "Persistence", "HealthData", "Purchases", "Sync", "Reminders",
        ]),
        .target(name: "TodayFeature", dependencies: ["AppCore", "DesignSystem", "HabitFeature", "Domain", "Persistence"]),
        .target(name: "HabitFeature", dependencies: ["AppCore", "DesignSystem", "Domain", "Persistence"]),
        .target(name: "InsightsFeature", dependencies: ["AppCore", "DesignSystem", "Domain", "Persistence"]),
        .target(name: "PaywallFeature", dependencies: ["AppCore", "DesignSystem", "Purchases", "Domain"]),
        .target(name: "SettingsFeature", dependencies: ["AppCore", "DesignSystem", "PaywallFeature", "Sync", "Persistence", "Domain", "Purchases"]),
        .target(name: "AppFeature", dependencies: [
            "AppCore", "DesignSystem", "Domain", "TodayFeature", "HabitFeature", "InsightsFeature",
            "PaywallFeature", "SettingsFeature",
        ]),
        .target(name: "WidgetSupport", dependencies: ["Domain", "Persistence", "DesignSystem"]),

        .testTarget(name: "DomainTests", dependencies: ["Domain"]),
        .testTarget(name: "PersistenceTests", dependencies: ["Persistence", "Domain"]),
        .testTarget(name: "HealthDataTests", dependencies: ["HealthData", "Domain"]),
        .testTarget(name: "SyncTests", dependencies: ["Sync", "Persistence", "Domain"]),
        .testTarget(name: "FeatureTests", dependencies: [
            "AppCore", "TodayFeature", "HabitFeature", "InsightsFeature", "PaywallFeature",
            "Domain", "Persistence", "HealthData", "Purchases", "Reminders",
        ]),
        .testTarget(name: "RemindersTests", dependencies: ["Reminders", "Domain"]),
    ],
    swiftLanguageModes: [.v6]
)
