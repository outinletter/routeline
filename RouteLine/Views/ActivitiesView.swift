import SwiftUI
import SwiftData

struct ActivitiesView: View {
    @Query(sort: \Activity.startDate, order: .reverse) private var activities: [Activity]
    @Environment(\.modelContext) private var context
    @State private var filter: Sport?
    @Environment(PeriodStore.self) private var period

    private var filtered: [Activity] {
        activities.filter { (filter == nil || $0.sport == filter) && period.contains($0.startDate) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PeriodBar()
                    summary
                }
                ForEach(filtered) { a in
                    NavigationLink(value: a) { ActivityRow(activity: a) }
                }
                .onDelete { idx in
                    let items = filtered
                    idx.forEach { context.delete(items[$0]) }
                }
            }
            .overlay {
                if activities.isEmpty {
                    ContentUnavailableView("No activities", systemImage: "figure.outdoor.cycle",
                                           description: Text("Import from Apple Health or FIT/GPX files in Settings."))
                }
            }
            .navigationTitle("Activities")
            .navigationDestination(for: Activity.self) { ActivityDetailView(activity: $0) }
            .toolbar {
                Menu {
                    Picker("Sport", selection: $filter) {
                        Text("All").tag(Sport?.none)
                        ForEach(Sport.allCases) { Label($0.label, systemImage: $0.icon).tag(Sport?.some($0)) }
                    }
                } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
            }
        }
    }

    private var summary: some View {
        let list = filtered
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 6)], spacing: 6) {
            StatTile(title: "Sessions", value: "\(list.count)")
            StatTile(title: "Distance", value: Fmt.km(list.reduce(0) { $0 + $1.distance }), unit: "km")
            StatTile(title: "Time", value: String(format: "%.1f", list.reduce(0) { $0 + $1.movingTime } / 3600), unit: "h")
            StatTile(title: "Load", value: Fmt.int(list.reduce(0) { $0 + $1.load }), info: .load)
        }
    }
}
