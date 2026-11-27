import SwiftUI
import SwiftData
import Charts

/// Entry point for the deeper analyses, grouped A–G.
struct AnalysisHubView: View {
    var body: some View {
        List {
            Section {
                NavigationLink { CompareView() } label: {
                    HubRow(icon: "arrow.left.arrow.right", title: "Compare periods", detail: "This period vs the previous one")
                }
                NavigationLink { RecordsView() } label: {
                    HubRow(icon: "trophy", title: "Progress and records", detail: "PR timeline, yearly curves, course history")
                }
            }
            Section {
                NavigationLink { EnduranceView() } label: {
                    HubRow(icon: "heart.text.square", title: "Endurance and efficiency", detail: "Aerobic output, stride, heat")
                }
                NavigationLink { RecoveryView() } label: {
                    HubRow(icon: "bed.double", title: "Recovery", detail: "HRV, resting HR, sleep vs performance")
                }
            }
            Section {
                NavigationLink { HabitsView() } label: {
                    HubRow(icon: "calendar", title: "Habits and volume", detail: "Calendar, streaks, goals, timing")
                }
                NavigationLink { MapInsightsView() } label: {
                    HubRow(icon: "map", title: "Map insights", detail: "New roads, regions")
                }
                NavigationLink { RaceView() } label: {
                    HubRow(icon: "flag.checkered", title: "Race prep", detail: "Taper projection, target gap, pacing")
                }
                NavigationLink { GearView() } label: {
                    HubRow(icon: "wrench.and.screwdriver", title: "Gear", detail: "Compare gear, predict replacement")
                }
            }
        }
        .navigationTitle("Deep analysis")
    }
}

private struct HubRow: View {
    let icon: String, title: String, detail: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(.orange).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Sport filter used by several analysis screens.
struct SportFilter: View {
    @Binding var sport: Sport
    var body: some View {
        Picker("Sport", selection: $sport) { ForEach(Sport.allCases) { Text($0.label).tag($0) } }
            .pickerStyle(.segmented)
    }
}

// MARK: - 1. Compare periods

struct CompareView: View {
    @Query(sort: \Activity.startDate) private var activities: [Activity]
    @Environment(PeriodStore.self) private var period
    @State private var sport: Sport = .ride

    var body: some View {
        let cur = period.effectiveInterval, prev = period.previousInterval
        let list = activities.filter { $0.sport == sport }
        let a = list.filter { cur.contains($0.startDate) }
        let b = list.filter { prev.contains($0.startDate) }
        ScrollView {
            VStack(spacing: 16) {
                PeriodBar()
                SportFilter(sport: $sport)
                Card(title: "Totals") { compareGrid(PeriodStats(a), PeriodStats(b), cur: cur, prev: prev) }
                Card(title: "Cumulative distance (km)") { cumulativeChart(a, cur, b, prev) }
            }
            .padding()
        }
        .navigationTitle("Compare periods")
    }

    private func label(_ i: DateInterval) -> String {
        "\(i.start.formatted(.dateTime.month().day())) – \(i.end.addingTimeInterval(-1).formatted(.dateTime.year().month().day()))"
    }

    private func compareGrid(_ x: PeriodStats, _ y: PeriodStats, cur: DateInterval, prev: DateInterval) -> some View {
        let ride = sport == .ride
        let rows: [(String, Double?, Double?, (Double) -> String, Bool)] = [
            ("Sessions", Double(x.count), Double(y.count), { String(Int($0)) }, true),
            ("Distance (km)", x.distance / 1000, y.distance / 1000, { String(format: "%.1f", $0) }, true),
            ("Time (h)", x.time / 3600, y.time / 3600, { String(format: "%.1f", $0) }, true),
            ("Climbing (m)", x.elevation, y.elevation, { String(Int($0)) }, true),
            ("Load", x.load, y.load, { String(Int($0)) }, true),
            (ride ? "Speed (km/h)" : "Pace (/km)", x.avgSpeed, y.avgSpeed, { ride ? Fmt.kmh($0) : Fmt.paceFromSpeed($0) }, true),
            ("Avg HR", x.avgHR, y.avgHR, { String(Int($0)) }, false),
            ("Avg NP (W)", ride ? x.avgNP : nil, ride ? y.avgNP : nil, { String(Int($0)) }, true),
        ]
        return VStack(alignment: .leading, spacing: 10) {
            Text("\(label(cur)) vs \(label(prev))").font(.caption).foregroundStyle(.secondary)
            ForEach(rows, id: \.0) { r in
                if r.1 != nil || r.2 != nil {
                    LabeledContent {
                        VStack(alignment: .trailing, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(r.1.map(r.3) ?? "–").monospacedDigit()
                                changeText(r.1, r.2, higherIsBetter: r.4).font(.caption)
                            }
                            Text("was \(r.2.map(r.3) ?? "–")").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    } label: {
                        Text(r.0)
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    private func changeText(_ a: Double?, _ b: Double?, higherIsBetter: Bool) -> some View {
        guard let a, let b, b > 0 else { return Text("–").foregroundStyle(.secondary) }
        let pct = (a - b) / b * 100
        let good = higherIsBetter ? pct >= 0 : pct <= 0
        return Text(String(format: "%@%.0f%%", pct >= 0 ? "+" : "", pct)).foregroundStyle(good ? .green : .red)
    }

    private struct CumPoint: Identifiable { let id: String; let day: Int; let km: Double; let series: String }

    private func cumulativeChart(_ a: [Activity], _ ai: DateInterval, _ b: [Activity], _ bi: DateInterval) -> some View {
        func points(_ list: [Activity], _ i: DateInterval, _ name: String) -> [CumPoint] {
            var total = 0.0
            var out = [CumPoint(id: "\(name)-0", day: 0, km: 0, series: name)]
            for x in list.sorted(by: { $0.startDate < $1.startDate }) {
                total += x.distance / 1000
                let d = Int(x.startDate.timeIntervalSince(i.start) / 86400)
                out.append(CumPoint(id: "\(name)-\(x.uid)", day: d, km: total, series: name))
            }
            return out
        }
        let pts = points(a, ai, "This period") + points(b, bi, "Previous")
        return Chart(pts) { p in
            LineMark(x: .value("Day", p.day), y: .value("km", p.km))
                .foregroundStyle(by: .value("Series", p.series))
                .interpolationMethod(.stepEnd)
        }
        .chartForegroundStyleScale(["This period": Color.orange, "Previous": Color.gray])
        .chartXAxisLabel("Day of period")
        .frame(height: 180)
    }
}

// MARK: - 2–4. Progress and records

struct RecordsView: View {
    @Query(sort: \Activity.startDate) private var activities: [Activity]
    @State private var sport: Sport = .ride

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                SportFilter(sport: $sport)
                if sport == .ride { yearlyPowerCard } else { yearlyVdotCard }
                prCard
                coursesCard
            }
            .padding()
        }
        .navigationTitle("Progress and records")
        .navigationDestination(for: Activity.self) { ActivityDetailView(activity: $0) }
    }

    private var list: [Activity] { activities.filter { $0.sport == sport } }

    private struct CurvePoint: Identifiable { let id: String; let x: Double; let watts: Double; let year: String }

    private var yearlyPowerCard: some View {
        let byYear = Dictionary(grouping: list.filter { !$0.powerCurve.isEmpty }) { Calendar.current.component(.year, from: $0.startDate) }
        let years = byYear.keys.sorted().suffix(5)
        var pts: [CurvePoint] = []
        for y in years {
            let acts = byYear[y] ?? []
            for (i, d) in PowerAnalysis.curveDurations.enumerated() {
                let best = acts.compactMap { $0.powerCurve.count > i ? $0.powerCurve[i] : nil }.max() ?? 0
                if best > 0 { pts.append(CurvePoint(id: "\(y)-\(d)", x: PowerAxis.x(d), watts: best, year: String(y))) }
            }
        }
        return Card(title: "Power curve by year", info: .cp) {
            if pts.isEmpty {
                Text("No rides with power yet.").font(.footnote).foregroundStyle(.secondary)
            } else {
                Chart(pts) { p in
                    LineMark(x: .value("Duration", p.x), y: .value("W", p.watts))
                        .foregroundStyle(by: .value("Year", p.year))
                }
                .powerCurveAxis()
                .chartLegend(position: .bottom)
                .frame(height: 220)
            }
        }
    }

    private var yearlyVdotCard: some View {
        let byYear = Dictionary(grouping: list) { Calendar.current.component(.year, from: $0.startDate) }
        let rows: [(String, Double)] = byYear.keys.sorted().compactMap { y in
            let best = byYear[y]!.flatMap { a in
                a.runBests.enumerated().compactMap { i, t in
                    i >= 1 && t > 0 ? RunAnalysis.vdot(distance: RunAnalysis.bestDistances[i], time: t) : nil
                }
            }.max()
            return best.map { (String(y), $0) }
        }
        return Card(title: "Best VDOT by year", info: .vdot) {
            if rows.isEmpty {
                Text("No runs with GPS yet.").font(.footnote).foregroundStyle(.secondary)
            } else {
                Chart(rows, id: \.0) { r in
                    BarMark(x: .value("Year", r.0), y: .value("VDOT", r.1)).foregroundStyle(.orange)
                        .annotation(position: .top) { Text(String(format: "%.1f", r.1)).font(.caption) }
                }
                .frame(height: 180)
            }
        }
    }

    private var prCard: some View {
        let events = Analytics.prTimeline(list)
        return Card(title: "Personal-record timeline") {
            if events.isEmpty {
                Text("Records appear here each time you beat a previous best.").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(events.prefix(40)) { e in
                if let a = activities.first(where: { $0.uid == e.uid }) {
                    NavigationLink(value: a) { prRow(e) }.buttonStyle(.plain)
                } else {
                    prRow(e)
                }
            }
        }
    }

    private func prRow(_ e: PREvent) -> some View {
        LabeledContent {
            VStack(alignment: .trailing) {
                Text(e.value).monospacedDigit()
                Text(e.improvement).font(.caption).foregroundStyle(.green).monospacedDigit()
            }
        } label: {
            Text(e.label)
            Text(e.date, format: .dateTime.year().month().day())
        }
        .font(.subheadline)
    }

    private var coursesCard: some View {
        let groups = Dictionary(grouping: list.filter { $0.courseID != nil }) { $0.courseID! }
            .filter { $0.value.count >= 2 }
            .sorted { $0.value.count > $1.value.count }
        return Card(title: "Course history") {
            if groups.isEmpty {
                Text("Routes you repeat are grouped automatically.").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(groups.prefix(15), id: \.key) { g in
                NavigationLink { CourseHistoryView(courseID: g.key) } label: {
                    LabeledContent {
                        Text("\(g.value.count)×").monospacedDigit()
                    } label: {
                        Text(g.value.last!.name).lineLimit(2)
                        Text("\(Fmt.km(g.value[0].distance)) km")
                    }
                    .font(.subheadline)
                }
            }
        }
    }
}

// MARK: - 2. Same-course trend

struct CourseHistoryView: View {
    let courseID: String
    @Query(sort: \Activity.startDate) private var activities: [Activity]

    var body: some View {
        let members = activities.filter { $0.courseID == courseID }
        let best = members.min { $0.movingTime < $1.movingTime }
        ScrollView {
            VStack(spacing: 16) {
                Card(title: "Time on this course (min)") {
                    Chart(members) { a in
                        LineMark(x: .value("Date", a.startDate), y: .value("min", a.movingTime / 60)).foregroundStyle(.orange)
                        PointMark(x: .value("Date", a.startDate), y: .value("min", a.movingTime / 60)).foregroundStyle(.orange)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 180)
                    if let best {
                        Text("Best \(Fmt.duration(best.movingTime)) on \(best.startDate.formatted(.dateTime.year().month().day()))")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Card(title: "Average heart rate (bpm)") {
                    Chart(members.filter { $0.avgHR != nil }) { a in
                        LineMark(x: .value("Date", a.startDate), y: .value("bpm", a.avgHR!)).foregroundStyle(.red)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 140)
                    Text("Faster times at the same or lower heart rate mean real fitness gains.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Card(title: "All efforts") {
                    ForEach(members.reversed()) { a in
                        NavigationLink(value: a) {
                            LabeledContent {
                                Text(Fmt.duration(a.movingTime)).monospacedDigit()
                            } label: {
                                Text(a.startDate, format: .dateTime.year().month().day())
                                if let hr = a.avgHR { Text("\(Int(hr)) bpm") }
                            }
                            .font(.subheadline)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding()
        }
        .navigationTitle(members.last?.name ?? "Course")
        .navigationDestination(for: Activity.self) { ActivityDetailView(activity: $0) }
    }
}
