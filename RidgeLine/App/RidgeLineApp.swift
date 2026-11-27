import SwiftUI
import SwiftData

@main
struct RidgeLineApp: App {
    init() { Profile.registerDefaults() }

    var body: some Scene {
        WindowGroup { RootView() }
            .modelContainer(for: [Activity.self, Gear.self])
    }
}

struct RootView: View {
    @State private var importer = ImportCoordinator()
    @State private var wellness = WellnessStore()
    @State private var period = PeriodStore()
    @AppStorage(ProfileKey.appearance) private var appearance = "system"

    var body: some View {
        TabView {
            TodayView().tabItem { Label("Today", systemImage: "sun.max") }
            ActivitiesView().tabItem { Label("Activities", systemImage: "list.bullet") }
            TrendsView().tabItem { Label("Trends", systemImage: "chart.xyaxis.line") }
            MapTabView().tabItem { Label("Heatmap", systemImage: "map") }
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .environment(importer)
        .environment(wellness)
        .environment(period)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
    }
}
