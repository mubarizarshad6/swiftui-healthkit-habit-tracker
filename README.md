<p align="center">
  <img src="docs/media/banner.png" alt="Tend, a native SwiftUI habit tracker with Apple Health goals, widgets and sync" width="100%">
</p>

<h1 align="center">Tend</h1>
<p align="center"><b>A native SwiftUI habit tracker with Apple Health goals, an interactive widget and sync</b></p>

<p align="center">
  <a href="https://github.com/mubarizarshad6/swiftui-healthkit-habit-tracker/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/mubarizarshad6/swiftui-healthkit-habit-tracker/actions/workflows/ci.yml/badge.svg"></a>
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6%20strict%20concurrency-F05138?logo=swift&logoColor=white">
  <img alt="iOS 18" src="https://img.shields.io/badge/iOS-18%2B-000000?logo=apple&logoColor=white">
  <img alt="SwiftUI, SwiftData, HealthKit, StoreKit 2, WidgetKit" src="https://img.shields.io/badge/SwiftUI-SwiftData%20%C2%B7%20HealthKit%20%C2%B7%20StoreKit%202-0A84FF">
  <img alt="Supabase" src="https://img.shields.io/badge/Supabase-RLS%20%2B%20Sign%20in%20with%20Apple-3FCF8E?logo=supabase&logoColor=white">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue"></a>
</p>

Tend tracks daily habits. Some you tick off yourself; others, like steps, sleep, exercise and mindful minutes, fill in from **Apple Health**. It shows streaks that understand weekly goals and days off, charts in **Swift Charts**, a home-screen **widget you can tick habits off from**, and a **StoreKit 2** subscription. Everything works offline with **SwiftData**. Signing in with Apple adds **Supabase** sync across devices.

It runs in **demo mode with zero setup**: open the project, press Run, and the simulator shows ten weeks of sample habits and sample health data.

> This is a public sample project by Mubariz Arshad, written to show how I build native iOS apps. It is not client work. All data in the demo is generated.

## See it in action

<table>
  <tr>
    <td width="40%" align="center"><img src="docs/media/demo.gif" alt="Ticking off habits on Today, opening the steps habit with its calendar and chart, then Insights" width="300"></td>
    <td>

**A day in Tend**

1. Tick off a habit and the dial fills in. Health goals fill in on their own from Apple Health.
2. Each habit has its streak, the last six weeks and a chart. The steps chart shows the goal line.
3. Insights shows how the last 30 days went, by day and by weekday.

<sub>Recorded by CI on the iPhone simulator, in demo mode with the clock fixed at 9:41.</sub>

</td>
  </tr>
</table>

<p align="center">
  <img src="docs/media/screens-1.png" alt="Today with the dial, a steps habit with calendar and goal chart, a weekly strength habit, and Insights" width="100%">
</p>

<p align="center">
  <img src="docs/media/screens-2.png" alt="The habit editor, the Tend Pro paywall, Settings, and Today in dark mode" width="100%">
</p>

<p align="center">
  <img src="docs/media/widgets.png" alt="The medium and small widgets in light and dark mode" width="100%">
</p>

## What it shows

**Native iOS, written the current way**
- **Swift 6 language mode** with complete concurrency checking. No warnings suppressed.
- SwiftUI with the **Observation** framework (`@Observable`). Each screen has its own model; an app-wide model holds the habit list, the plan and the account.
- **SwiftData** behind a repository actor. Screens never touch SwiftData objects, only Sendable value types, so nothing crosses threads unsafely.
- **15 Swift package modules** with one direction of dependency. The app target is a thin shell.
- **Dependency injection without a framework**: every outside service (HealthKit, StoreKit, Supabase, notifications, the clock) is a protocol with a live and a demo version, passed in one `AppEnvironment` value.

**Apple frameworks**
- **HealthKit**: daily totals with `HKStatisticsCollectionQueryDescriptor`. Sleep merges overlapping samples from watch and phone, so a night is never counted twice.
- **StoreKit 2**: verified transactions only, `Transaction.updates` for renewals, refunds and Ask to Buy, introductory-offer eligibility, restore. A local `.storekit` configuration runs the real client in tests.
- **WidgetKit + App Intents**: an interactive widget whose check buttons run an App Intent against the same SwiftData store, through a shared App Group.
- **Swift Charts**: daily and weekly completion, a goal line, weekday breakdown.
- **Sign in with Apple** with a SHA-256 nonce, and **local notifications** for reminders.

**Data rules that are easy to get wrong**
- **Days, not dates.** A habit done "on Tuesday" stays on Tuesday when you fly to Tokyo or the clocks change. Days are stored as calendar days and all day arithmetic is integer math, tested across both US daylight-saving changes and a UTC+5:45 zone.
- **Streaks** skip days a habit isn't due, treat an unfinished today as still open, and count weeks for "3 times a week" goals.
- **Local-first sync**: every change is saved on the phone first and marked for upload. Sync pushes those rows, then pulls the server's changes since its last cursor. Conflicts resolve last-writer-wins, enforced by the database, so an offline phone can't overwrite a newer edit.
- **Deletes sync too**, as tombstones. A row edited while its upload was in flight is not marked as sent.

**Backend (Supabase)**
- Postgres tables with **Row Level Security** on every row, a trigger that enforces last-writer-wins and stamps a server change clock, and **account deletion** for App Store guideline 5.1.1(v).
- The publishable key is the only key in the app. There is no service key anywhere in the repo.

## Quality

| Check | What runs |
| --- | --- |
| Swift package tests | **66 Swift Testing tests**: calendar days across time zones and daylight saving, streak rules, insights, plan limits, the SwiftData repository (idempotent writes, tombstones, last-writer-wins, in-flight edits), sleep merging, sync between two simulated devices (conflicts, deletions, failed uploads, paging), reminders, and the screens' logic against a real in-memory store |
| App tests | **6 StoreKit tests** on the real client with a local App Store (purchase, refund, expiry, Ask to Buy, trial eligibility) and a **widget render** test |
| UI tests | **4 XCUITest flows**: check off a habit, habit detail, Insights and the paywall, the free-plan limit then adding a habit with Pro, dark mode. They also take the screenshots in this README |
| Database | **18 pgTAP tests**: users can't read, add to or overwrite each other's rows, older writes are ignored, owners can't be changed, signed-out callers get nothing, account deletion removes everything |

All of it runs in GitHub Actions on every push: the iOS suites on a macOS runner and the database tests against Postgres.

## Architecture

```mermaid
flowchart TB
  subgraph App["App and widget targets (thin)"]
    TendApp --> AppFeature
    Widget[TendWidget + App Intent] --> WidgetSupport
  end
  AppFeature --> TodayFeature & InsightsFeature & SettingsFeature & PaywallFeature
  TodayFeature --> HabitFeature
  TodayFeature & InsightsFeature & SettingsFeature & PaywallFeature & HabitFeature --> AppCore & DesignSystem
  AppCore --> Persistence & HealthData & Purchases & Sync & Reminders
  WidgetSupport --> Persistence & DesignSystem
  Sync --> Persistence
  Persistence & HealthData & Purchases & Sync & Reminders & DesignSystem --> Domain
  Sync -.-> Supabase[(Supabase: Postgres + RLS)]
  HealthData -.-> HealthKit
  Purchases -.-> StoreKit
  Persistence -.-> SwiftData[(SwiftData in an App Group)]
```

**One sync pass**

```mermaid
sequenceDiagram
  autonumber
  participant UI as Screens / widget
  participant DB as SwiftData (on device)
  participant S as SyncEngine
  participant API as Supabase (RLS)
  UI->>DB: write check-in (marked "needs push")
  S->>DB: rows marked "needs push"
  S->>API: upsert habits, then check-ins
  API->>API: trigger: keep the newer updated_at, stamp server clock
  S->>DB: clear the mark only if the row didn't change meanwhile
  S->>API: rows changed after my cursor (paged)
  API-->>S: changes from other devices
  S->>DB: apply, last writer wins, save cursor
```

## Run it

**Demo mode (no accounts, no keys):**

```bash
git clone https://github.com/mubarizarshad6/swiftui-healthkit-habit-tracker
cd swiftui-healthkit-habit-tracker
brew install xcodegen
xcodegen generate
open Tend.xcodeproj    # choose an iPhone simulator and press Run
```

Debug builds start in demo mode: sample habits, sample health data and a simulated App Store, so nothing is charged. Settings has a "Simulate Tend Pro" switch. Simulator builds are signed locally, so no Apple Developer account is needed.

**With Apple Health and StoreKit:** add `-live` to the scheme's launch arguments. The scheme uses `Tend.storekit`, so purchases run against Xcode's local App Store. On a device, set your team in `project.yml` (`DEVELOPMENT_TEAM`).

**With sync:**

1. Create a Supabase project and run the migration: `supabase link` then `supabase db push`.
2. Enable the Apple provider (Authentication > Providers > Apple) and add `com.mubarizarshad.tend` (or your bundle ID) as a client ID.
3. Copy `Config/Secrets.example.xcconfig` to `Config/Secrets.xcconfig` and add your project URL and publishable key.
4. Regenerate the project. Settings now shows Sign in with Apple.

Tests: `xcodebuild test -scheme TendKit-Package` in `Packages/TendKit` for the package, the `Tend` scheme for app and UI tests, and `supabase db start && supabase test db` for the database.

## Project structure

```
App/                      @main, launch options (demo, UI testing, fixed clock), assets
Widget/                   Widget configuration, timeline provider, ToggleHabitIntent
Packages/TendKit/
  Sources/Domain/         LocalDay, Habit, Schedule, streaks, insights, plan rules (pure Swift)
  Sources/Persistence/    SwiftData records and the repository actor
  Sources/HealthData/     HealthKit client, sleep merging, demo data
  Sources/Purchases/      StoreKit 2 client and a simulated store
  Sources/Sync/           Sync engine, Supabase auth and PostgREST store
  Sources/Reminders/      Local notification scheduling
  Sources/DesignSystem/   Palette, type, dial, check mark, calendar grid
  Sources/AppCore/        AppEnvironment, AppModel, demo seed data
  Sources/*Feature/       Today, Habit (editor and detail), Insights, Paywall, Settings, root
  Sources/WidgetSupport/  Widget layout and data, shared with the tests
  Tests/                  Swift Testing suites
AppTests/                 StoreKit and widget render tests
UITests/                  XCUITest flows and screenshots
supabase/                 Migration (tables, RLS, triggers, account deletion) and pgTAP tests
project.yml               XcodeGen spec; the .xcodeproj is generated
```

## Decisions and trade-offs

- **Plain SwiftUI and Observation, no architecture framework.** Feature models are small `@Observable` classes and services are protocols. It is easy to read, easy to test, and does not tie a client's codebase to a third-party library.
- **A Swift package for everything but the app shell.** Modules compile and test on their own, and module boundaries keep the dependency direction honest.
- **Value types out of SwiftData.** The repository is an actor that maps records to Sendable structs. That keeps Swift 6 strict concurrency clean and lets screens and the widget share one store safely.
- **Health totals become check-ins.** Apple Health values are copied into the same check-in rows as manual ticks, so streaks, the widget and sync have one source of truth, and a habit's history survives revoked Health access.
- **Last-writer-wins on the server.** For habits and daily ticks, a newer edit is almost always the intended one. The trigger makes this impossible to bypass from any client.
- **XcodeGen.** The project file is generated, so it never conflicts and every setting is in a readable YAML file.

## Not included

There is no Apple Watch app. Pro is checked on the device with StoreKit 2; Pro features are not enforced on the server, and App Store Server Notifications are not wired up. HealthKit has no data on a CI simulator, so the screenshots use demo data and the live HealthKit queries are not covered by automated tests; the sleep-merging logic they rely on is.

## License

MIT. See [LICENSE](LICENSE). Privacy notes: [PRIVACY.md](PRIVACY.md).
