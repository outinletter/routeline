import SwiftUI
import SwiftData

struct TodayView: View {
    @Query(sort: \Activity.startDate, order: .reverse) private var activities: [Activity]
    @Query private var gears: [Gear]
    @Environment(WellnessStore.self) private var wellness
    @AppStorage(ProfileKey.healthConnected) private var healthConnected = false

    var body: some View {
        let loads = activities.map { ($0.startDate, $0.load) }
        let pmc = LoadModel.pmc(loads)
        let acwr = LoadModel.acwr(loads)
        let readiness = Readiness.evaluate(wellness: wellness.days, tsb: pmc.last?.tsb, acwr: acwr)

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if activities.isEmpty {
                        Card(title: "Welcome to RidgeLine") {
                            Text("Bring in your rides and runs. Everything is analyzed on this iPhone — no account, no server.")
                                .font(.subheadline).foregroundStyle(.secondary)
                            ImportControls()
                        }
                    }
                    readinessCard(readiness)
                    if let day = pmc.last { loadCard(day, acwr: acwr) }
                    weekCard
                    if let last = activities.first { latestCard(last) }
                    gearAlerts
                }
                .padding()
            }
            .navigationTitle("Today")
            .navigationDestination(for: Activity.self) { ActivityDetailView(activity: $0) }
            .task { if healthConnected && !wellness.loaded { await wellness.refresh() } }
            .refreshable { if healthConnected { await wellness.refresh() } }
        }
    }

    private func readinessCard(_ r: ReadinessResult) -> some View {
        Card(title: "Readiness", info: .readiness) {
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Color(.systemGray5), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: Double(r.score ?? 0) / 100)
                        .stroke(color(r.score), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(r.score.map(String.init) ?? "–").font(.title.bold()).monospacedDigit()
                }
                .frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.headline).font(.title3.bold())
                    Text(r.advice).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(r.reasons, id: \.self) { Label($0, systemImage: "circle.fill").font(.footnote).labelStyle(BulletLabel()) }
            if let warning = Analytics.overtrainingWarning(wellness: wellness.days,
                                                           acwr: LoadModel.acwr(activities.map { ($0.startDate, $0.load) })) {
                Label(warning, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
            }
            if !healthConnected {
                Text("Connect Apple Health in Settings to use HRV, resting heart rate and sleep.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func color(_ s: Int?) -> Color {
        guard let s else { return .gray }
        return s >= 75 ? .green : s >= 50 ? .yellow : .red
    }

    private func loadCard(_ d: DayLoad, acwr: Double?) -> some View {
        Card(title: "Training load", info: .tsb) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2), spacing: 8) {
                StatTile(title: "Fitness", value: Fmt.int(d.ctl), info: .ctl)
                StatTile(title: "Fatigue", value: Fmt.int(d.atl), info: .atl)
                StatTile(title: "Form", value: Fmt.int(d.ctl - d.atl), info: .tsb)
                StatTile(title: "Load ratio", value: acwr.map { String(format: "%.2f", $0) } ?? "–", info: .acwr)
            }
        }
    }

    private var weekCard: some View {
        let start = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        let week = activities.filter { $0.startDate >= start }
        return Card(title: "This week") {
            LazyVGrid(columns: metricColumns, spacing: 8) {
                StatTile(title: "Ride", value: Fmt.km(week.filter { $0.sport == .ride }.reduce(0) { $0 + $1.distance }), unit: "km")
                StatTile(title: "Run", value: Fmt.km(week.filter { $0.sport == .run }.reduce(0) { $0 + $1.distance }), unit: "km")
                StatTile(title: "Time", value: Fmt.duration(week.reduce(0) { $0 + $1.movingTime }))
                StatTile(title: "Load", value: Fmt.int(week.reduce(0) { $0 + $1.load }), info: .load)
                StatTile(title: "Sessions", value: "\(week.count)")
                StatTile(title: "Climbing", value: Fmt.int(week.reduce(0) { $0 + $1.elevationGain }), unit: "m")
            }
        }
    }

    private func latestCard(_ a: Activity) -> some View {
        Card(title: "Latest activity") {
            NavigationLink(value: a) { ActivityRow(activity: a) }.buttonStyle(.plain)
            ForEach(Insights.forActivity(a, history: Array(activities.prefix(500))), id: \.self) {
                Label($0, systemImage: "circle.fill").font(.footnote).labelStyle(BulletLabel())
            }
        }
    }

    @ViewBuilder private var gearAlerts: some View {
        let worn = gears.filter { !$0.retired && $0.limitKm > 0 && $0.wear >= 0.9 }
        if !worn.isEmpty {
            Card(title: "Gear check") {
                ForEach(worn) { g in
                    Label("\(g.name): \(Int(g.totalKm)) of \(Int(g.limitKm)) km — time to inspect or replace.",
                          systemImage: "wrench.and.screwdriver")
                        .font(.footnote)
                }
            }
        }
    }
}

struct BulletLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.font(.system(size: 5)).foregroundStyle(.orange)
            configuration.title
        }
    }
}
