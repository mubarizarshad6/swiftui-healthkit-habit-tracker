import AppCore
import DesignSystem
import Domain
import InsightsFeature
import PaywallFeature
import SettingsFeature
import SwiftUI
import TodayFeature

public struct RootView: View {
    enum TabID: Hashable { case today, insights, settings }

    @State private var app: AppModel
    @State private var tab: TabID = .today
    @Environment(\.scenePhase) private var scenePhase

    public init(app: AppModel) {
        _app = State(initialValue: app)
    }

    public var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "checklist", value: TabID.today) {
                TodayView(app: app)
            }
            Tab("Insights", systemImage: "chart.bar.xaxis", value: TabID.insights) {
                InsightsView(app: app)
            }
            Tab("Settings", systemImage: "gearshape", value: TabID.settings) {
                SettingsView(app: app)
            }
        }
        .tint(Palette.accent)
        .sheet(item: $app.paywall) { reason in
            PaywallView(app: app, reason: reason)
        }
        .task { await app.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await app.didBecomeActive() } }
        }
        .onOpenURL { url in
            // tend://today from the widget.
            if url.host() == "today" { tab = .today }
        }
    }
}
