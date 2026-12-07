import AppCore
import AppFeature
import Persistence
import Sync
import SwiftData
import SwiftUI
import WidgetKit

@main
struct TendApp: App {
    @State private var app: AppModel
    private let launch: LaunchConfiguration

    init() {
        let launch = LaunchConfiguration()
        self.launch = launch
        _app = State(initialValue: AppModel(environment: Self.makeEnvironment(launch)))
    }

    var body: some Scene {
        WindowGroup {
            RootView(app: app)
                .preferredColorScheme(launch.colorScheme)
                .onChange(of: app.revision) {
                    WidgetCenter.shared.reloadAllTimelines()
                }
        }
    }

    private static func makeEnvironment(_ launch: LaunchConfiguration) -> AppEnvironment {
        let name = launch.isDemo ? TendStore.demoName : TendStore.liveName
        let container: ModelContainer
        do {
            container = try TendStore.makeContainer(inMemory: launch.inMemory, name: name, appGroup: TendStore.appGroup)
        } catch {
            // The store could not be opened (for example a failed migration). Keep the app usable
            // with an in-memory store rather than crashing; nothing is written over the old file.
            container = try! TendStore.makeContainer(inMemory: true)
        }
        if !launch.inMemory { TendStore.activeName = name }

        if launch.isDemo {
            return .demo(container: container, now: launch.now, calendar: launch.calendar, preferences: Preferences(defaults: launch.defaults))
        }
        return .live(container: container, supabase: SupabaseConfig.fromBundle())
    }
}
