import SwiftUI
import SwiftData
import Charts
import CoreLocation

// MARK: - D. Habits and volume (12–16)

struct HabitsView: View {
    @Query(sort: \Activity.startDate) private var activities: [Activity]
    @Environment(PeriodStore.self) private var period
    @AppStorage("goal.rideKm") private var goalRideKm = 400.0
    @AppStorage("goal.runKm") private var goalRunKm = 100.0

    private var inPeriod: [Activity] { activities.filter { period.contains($0.startDate) } }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                calendarCard
                goalCard
                PeriodBar()
                timingCard
                shareCard
            }
            .padding()
        }
        .navigationTitle("Habits and volume")
    }

    // 13. Calendar heatmap and streaks
    private var calendarCard: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        var daily: [Date: Double] = [:]
        for a in activities { daily[cal.startOfDay(for: a.startDate), default: 0] += a.load }
        let weekStart = cal.dateInterval(of: .weekOfYear, for: today)!.start
        let first = cal.date(byAdding: .weekOfYear, value: -52, to: weekStart)!
        let maxLoad = max(daily.values.max() ?? 1, 1)
        let weeks: [[Date]] = (0..<53).map { w in
            (0..<7).map { d in cal.date(byAdding: .day, value: w * 7 + d, to: first)! }
        }
        var streak = 0
        var day = daily[today] != nil ? today : cal.date(byAdding: .day, value: -1, to: today)!
        while daily[day] != nil { streak += 1; day = cal.date(byAdding: .day, value: -1, to: day)! }
        var longest = 0, run = 0
        var d = first
        while d <= today {
            if daily[d] != nil { run += 1; longest = max(longest, run) } else { run = 0 }
            d = cal.date(byAdding: .day, value: 1, to: d)!
        }
        let activeDays = daily.keys.filter { $0 >= first }.count

        return Card(title: "Last 12 months") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(weeks.indices, id: \.self) { w in
                        VStack(spacing: 2) {
                            ForEach(weeks[w], id: \.self) { date in
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(cellColor(date > today ? nil : daily[date], max: maxLoad))
                                    .frame(width: 9, height: 9)
                            }
                        }
                    }
                }
            }
            .defaultScrollAnchor(.trailing)
            LazyVGrid(columns: metricColumns, spacing: 8) {
                StatTile(title: "Active days", value: "\(activeDays)")
                StatTile(title: "Current streak", value: "\(streak)", unit: "days")
                StatTile(title: "Longest streak", value: "\(longest)", unit: "days")
            }
        }
    }

    private func cellColor(_ load: Double?, max: Double) -> Color {
        guard let load else { return Color(.systemGray5) }
        return Color.orange.opacity(0.25 + 0.75 * min(load / max, 1))
    }

    // 15. Monthly goals
    private var goalCard: some View {
        let cal = Calendar.current
        let month = cal.dateInterval(of: .month, for: .now)!
        let thisMonth = activities.filter { month.contains($0.startDate) }
        let elapsed = Date.now.timeIntervalSince(month.start) / month.duration
        return Card(title: "Monthly goals") {
            ForEach(Sport.allCases) { s in
                let km = thisMonth.filter { $0.sport == s }.reduce(0) { $0 + $1.distance } / 1000
                let goal = s == .ride ? goalRideKm : goalRunKm
                let projected = elapsed > 0.05 ? km / elapsed : km
                VStack(alignment: .leading, spacing: 4) {
                    LabeledContent {
                        Text(String(format: "%.0f / %.0f km", km, goal)).monospacedDigit()
                    } label: {
                        Label(s.label, systemImage: s.icon)
                    }
                    .font(.subheadline)
                    ProgressView(value: goal > 0 ? min(km / goal, 1) : 0).tint(projected >= goal ? .green : .orange)
                    Text(String(format: "On pace for %.0f km this month", projected)).font(.caption).foregroundStyle(.secondary)
                    Stepper("Goal: \(Int(goal)) km", value: s == .ride ? $goalRideKm : $goalRunKm, in: 0...5000, step: s == .ride ? 50 : 10)
                        .font(.caption)
                }
            }
        }
    }

    // 12 & 14. When you train and when you perform best
    private var timingCard: some View {
        let cal = Calendar.current
        let list = inPeriod
        let means = Analytics.sportMeanEF(activities)
        let symbols = cal.shortWeekdaySymbols
        let byWeekday: [(String, Int)] = (1...7).map { wd in (symbols[wd - 1], list.filter { cal.component(.weekday, from: $0.startDate) == wd }.count) }
        let slots = [("Early", 4..<8), ("Morning", 8..<12), ("Afternoon", 12..<17), ("Evening", 17..<21), ("Night", 21..<28)]
        let bySlot: [(String, Int, Double?)] = slots.map { name, range in
            let acts = list.filter { a in
                let h = cal.component(.hour, from: a.startDate)
                return range.contains(h) || range.contains(h + 24)
            }
            return (name, acts.count, Series.mean(acts.compactMap { Analytics.performanceIndex($0, sportMean: means) }))
        }
        let best = bySlot.filter { $0.2 != nil && $0.1 >= 3 }.max { $0.2! < $1.2! }
        return Card(title: "When you train", subtitle: period.title) {
            Text("Sessions by weekday").font(.caption).foregroundStyle(.secondary)
            Chart(byWeekday, id: \.0) { BarMark(x: .value("Day", $0.0), y: .value("Sessions", $0.1)).foregroundStyle(.orange) }
                .frame(height: 110)
            Text("Sessions and efficiency by time of day").font(.caption).foregroundStyle(.secondary)
            Chart(bySlot, id: \.0) { s in
                BarMark(x: .value("Time", s.0), y: .value("Sessions", s.1)).foregroundStyle(.orange.opacity(0.6))
                    .annotation(position: .top) {
                        if let p = s.2 { Text(String(format: "%.0f%%", p)).font(.caption2) }
                    }
            }
            .frame(height: 120)
            if let best {
                Text("You tend to be most efficient in the \(best.0.lowercased()) (\(Int(best.2!))% of your average).")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // 16. Sport share
    private var shareCard: some View {
        let list = inPeriod
        let rows: [(String, Double, Double)] = Sport.allCases.map { s in
            let a = list.filter { $0.sport == s }
            return (s.label, a.reduce(0) { $0 + $1.load }, a.reduce(0) { $0 + $1.movingTime } / 3600)
        }
        return Card(title: "Sport mix", subtitle: period.title, info: .load) {
            if rows.allSatisfy({ $0.1 == 0 }) {
                Text("No activities in this period.").font(.footnote).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 12) {
                    Chart(rows, id: \.0) { r in
                        SectorMark(angle: .value("Load", r.1), innerRadius: .ratio(0.55))
                            .foregroundStyle(by: .value("Sport", r.0))
                    }
                    .chartForegroundStyleScale(["Ride": Color.orange, "Run": Color.teal])
                    .frame(height: 150)
                    ForEach(rows, id: \.0) { r in
                        LabeledContent(r.0, value: "load \(Int(r.1)) · \(String(format: "%.1f", r.2)) h").font(.subheadline)
                    }
                }
            }
        }
    }
}

// MARK: - E. Map insights (17, 19)

struct MapInsightsView: View {
    @Query(sort: \Activity.startDate) private var activities: [Activity]
    @Environment(PeriodStore.self) private var period
    @State private var explore: (months: [ExploreMonth], newShare: Double, cells: Int)?
    @State private var placeNames: [String: String] = [:]
    @State private var lookingUp = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PeriodBar()
                exploreCard
                regionsCard
            }
            .padding()
        }
        .navigationTitle("Map insights")
        .task(id: "\(activities.count)") {
            let routes = activities.map { (date: $0.startDate, route: $0.route) }
            explore = await Task.detached { Analytics.exploration(routes) }.value
        }
    }

    private var exploreCard: some View {
        let months = (explore?.months ?? []).filter { period.contains($0.month) || period.interval == nil }
        let newKm = months.reduce(0) { $0 + $1.newKm }, repeatKm = months.reduce(0) { $0 + $1.repeatKm }
        return Card(title: "New roads vs familiar roads") {
            if explore == nil {
                ProgressView()
            } else if months.isEmpty {
                Text("No GPS activities in this period.").font(.footnote).foregroundStyle(.secondary)
            } else {
                Chart {
                    ForEach(months) { m in
                        BarMark(x: .value("Month", m.month, unit: .month), y: .value("km", m.newKm)).foregroundStyle(by: .value("Type", "New"))
                        BarMark(x: .value("Month", m.month, unit: .month), y: .value("km", m.repeatKm)).foregroundStyle(by: .value("Type", "Familiar"))
                    }
                }
                .chartForegroundStyleScale(["New": Color.green, "Familiar": Color.orange.opacity(0.5)])
                .frame(height: 170)
                let share = newKm + repeatKm > 0 ? newKm / (newKm + repeatKm) * 100 : 0
                Text(String(format: "%.0f%% of your distance in this period was on roads you had never used before. Unique ground covered: about %.0f km.",
                            share, Double(explore!.cells) * 0.1))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private struct Region: Identifiable { let id: String; let lat: Double; let lon: Double; let count: Int; let km: Double }

    private var regionsCard: some View {
        let list = activities.filter { period.contains($0.startDate) }
        let groups = Dictionary(grouping: list.filter { !$0.route.isEmpty }) { a -> String in
            let p = a.route[0]
            return "\((p[0] * 10).rounded() / 10),\((p[1] * 10).rounded() / 10)"
        }
        let regions = groups.map { k, v in
            Region(id: k, lat: v[0].route[0][0], lon: v[0].route[0][1], count: v.count, km: v.reduce(0) { $0 + $1.distance } / 1000)
        }.sorted { $0.km > $1.km }
        return Card(title: "Where you train") {
            if regions.isEmpty {
                Text("No GPS activities in this period.").font(.footnote).foregroundStyle(.secondary)
            } else {
                ForEach(regions.prefix(10)) { r in
                    HStack {
                        Text(placeNames[r.id] ?? String(format: "%.1f°, %.1f°", r.lat, r.lon)).lineLimit(2)
                        Spacer(minLength: 8)
                        Text("\(r.count)× · \(Int(r.km)) km").font(.caption).foregroundStyle(.secondary).monospacedDigit().fixedSize()
                    }
                    .font(.subheadline)
                }
                if placeNames.isEmpty {
                    Button(lookingUp ? "Looking up…" : "Show place names") {
                        Task { await lookUp(Array(regions.prefix(10))) }
                    }
                    .disabled(lookingUp)
                    Text("Place names come from Apple's geocoding service, which receives one approximate location per area.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func lookUp(_ regions: [Region]) async {
        lookingUp = true
        defer { lookingUp = false }
        let geocoder = CLGeocoder()
        for r in regions {
            let loc = CLLocation(latitude: (r.lat * 10).rounded() / 10, longitude: (r.lon * 10).rounded() / 10)
            if let p = try? await geocoder.reverseGeocodeLocation(loc).first {
                placeNames[r.id] = [p.locality ?? p.subAdministrativeArea, p.administrativeArea].compactMap { $0 }.joined(separator: ", ")
            }
        }
    }
}
