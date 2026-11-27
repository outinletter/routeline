import SwiftUI
import SwiftData
import Charts

struct TrendsView: View {
    @Query(sort: \Activity.startDate) private var activities: [Activity]
    @State private var sport: Sport = .ride
    @AppStorage(ProfileKey.ftp) private var ftp = 200.0
    @AppStorage(ProfileKey.weight) private var weight = 70.0

    @Environment(PeriodStore.self) private var period

    private var sportActivities: [Activity] { activities.filter { $0.sport == sport } }

    /// The selected period, or the last `days` days when "All time" is selected.
    private func window(_ days: Int) -> DateInterval {
        period.interval ?? DateInterval(start: Calendar.current.date(byAdding: .day, value: -days, to: .now)!,
                                        end: Date.now.addingTimeInterval(1))
    }
    private func windowLabel(_ days: Int) -> String { period.interval == nil ? "last \(days) days" : period.title }
    private func acts(in w: DateInterval) -> [Activity] { sportActivities.filter { w.contains($0.startDate) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if activities.isEmpty {
                        ContentUnavailableView("No data yet", systemImage: "chart.xyaxis.line",
                                               description: Text("Import activities to see fitness, fatigue and form."))
                    } else {
                        NavigationLink { AnalysisHubView() } label: {
                            Label("Deep analysis: compare, records, recovery, race prep…", systemImage: "sparkle.magnifyingglass")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        PeriodBar()
                        pmcCard
                        Picker("Sport", selection: $sport) {
                            ForEach(Sport.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        intensityCard
                        volumeCard
                        if sport == .ride { powerCard } else { runCard }
                        efficiencyCard
                    }
                }
                .padding()
            }
            .navigationTitle("Trends")
            .navigationDestination(for: Activity.self) { ActivityDetailView(activity: $0) }
        }
    }

    // MARK: Fitness / fatigue / form

    private var pmcCard: some View {
        let w = window(120)
        let pmc = LoadModel.pmc(activities.map { ($0.startDate, $0.load) }).filter { w.contains($0.date) }
        return Card(title: "Fitness, fatigue & form", subtitle: windowLabel(120), info: .tsb) {
            Chart {
                ForEach(pmc) { d in
                    BarMark(x: .value("Day", d.date, unit: .day), y: .value("Value", d.tsb))
                        .foregroundStyle(by: .value("Metric", "Form"))
                }
                ForEach(pmc) { d in
                    LineMark(x: .value("Day", d.date, unit: .day), y: .value("Value", d.ctl))
                        .foregroundStyle(by: .value("Metric", "Fitness"))
                }
                ForEach(pmc) { d in
                    LineMark(x: .value("Day", d.date, unit: .day), y: .value("Value", d.atl))
                        .foregroundStyle(by: .value("Metric", "Fatigue"))
                }
            }
            .chartForegroundStyleScale(["Fitness": Color.blue, "Fatigue": Color.pink, "Form": Color.green.opacity(0.45)])
            .frame(height: 200)
            if let last = pmc.last {
                Text(formMessage(last.ctl - last.atl)).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func formMessage(_ tsb: Double) -> String {
        switch tsb {
        case ..<(-30): "Form is very low — you are overreaching. Back off for a few days."
        case ..<(-10): "Productive training zone: fitness is building."
        case ..<5: "Neutral: maintaining."
        case ..<25: "Fresh — a good window for a race or a key test."
        default: "Very fresh — fitness may be fading if this lasts."
        }
    }

    // MARK: Intensity distribution

    private var intensityCard: some View {
        var z = [0.0, 0.0, 0.0]
        for a in acts(in: window(28)) where a.zoneTimes.count == 3 {
            for i in 0..<3 { z[i] += a.zoneTimes[i] }
        }
        let total = z.reduce(0, +)
        let names = ["Easy", "Moderate", "Hard"]
        return Card(title: "Intensity split", subtitle: windowLabel(28), info: .polarized) {
            if total > 0 {
                Chart {
                    ForEach(0..<3, id: \.self) { i in
                        BarMark(x: .value("Share", z[i] / total * 100), y: .value("Zone", names[i]))
                            .foregroundStyle(i == 0 ? Color.green : i == 1 ? Color.yellow : Color.red)
                            .annotation(position: .trailing) { Text("\(Int((z[i] / total * 100).rounded()))%").font(.caption) }
                    }
                }
                .chartXScale(domain: 0...100)
                .frame(height: 110)
                Text(polarizedMessage(z.map { $0 / total })).font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("No heart-rate or power data in this period.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func polarizedMessage(_ s: [Double]) -> String {
        if s[1] > 0.25 { return "Lots of moderate 'grey zone' time. Make easy days easier and keep hard days truly hard." }
        if s[0] >= 0.75 && s[2] >= 0.05 { return "Well polarized: mostly easy with focused hard work." }
        if s[2] < 0.05 { return "Almost no hard work. One or two interval sessions a week would raise your ceiling." }
        return "Balanced distribution."
    }

    // MARK: Volume

    private var volumeCard: some View {
        let cal = Calendar.current
        let w = window(84)
        let days = w.duration / 86400
        let unit: Calendar.Component = days <= 35 ? .day : days <= 200 ? .weekOfYear : .month
        let unitName = unit == .day ? "Daily" : unit == .weekOfYear ? "Weekly" : "Monthly"
        var buckets: [(Date, Double)] = []
        var start = cal.dateInterval(of: unit, for: w.start)?.start ?? w.start
        let list = sportActivities
        while start < w.end {
            let end = cal.date(byAdding: unit, value: 1, to: start)!
            let km = list.filter { $0.startDate >= start && $0.startDate < end }.reduce(0) { $0 + $1.distance } / 1000
            buckets.append((start, km))
            start = end
        }
        return Card(title: "\(unitName) distance (km)", subtitle: windowLabel(84)) {
            Chart(buckets, id: \.0) { b in
                BarMark(x: .value("Date", b.0, unit: unit), y: .value("km", b.1)).foregroundStyle(.orange)
            }
            .frame(height: 150)
        }
    }

    // MARK: Cycling power

    private var powerCard: some View {
        let rides = sportActivities.filter { !$0.powerCurve.isEmpty }
        let n = PowerAnalysis.curveDurations.count
        func best(_ list: [Activity]) -> [Double] {
            (0..<n).map { i in list.compactMap { $0.powerCurve.count > i ? $0.powerCurve[i] : nil }.max() ?? 0 }
        }
        let allTime = best(rides)
        let w = window(90)
        let recent = best(rides.filter { w.contains($0.startDate) })
        let cp = PowerAnalysis.criticalPower(recent)
        let i20 = PowerAnalysis.index(of: 1200)!
        let estFTP = cp?.cp ?? (recent[i20] > 0 ? recent[i20] * 0.95 : nil)

        return Card(title: "Power curve", subtitle: windowLabel(90), info: .cp) {
            if rides.isEmpty {
                Text("No rides with power yet.").font(.footnote).foregroundStyle(.secondary)
            } else {
                Chart {
                    ForEach(0..<n, id: \.self) { i in
                        if allTime[i] > 0 {
                            LineMark(x: .value("Duration", PowerAxis.x(PowerAnalysis.curveDurations[i])), y: .value("W", allTime[i]))
                                .foregroundStyle(by: .value("Period", "All time"))
                        }
                        if recent[i] > 0 {
                            LineMark(x: .value("Duration", PowerAxis.x(PowerAnalysis.curveDurations[i])), y: .value("W", recent[i]))
                                .foregroundStyle(by: .value("Period", "Selected period"))
                        }
                    }
                }
                .chartForegroundStyleScale(["All time": Color.gray, "Selected period": Color.orange])
                .powerCurveAxis()
                .chartLegend(position: .bottom)
                .frame(height: 200)
                LazyVGrid(columns: metricColumns, spacing: 8) {
                    StatTile(title: "Est. FTP", value: Fmt.int(estFTP), unit: "W", info: .ftp)
                    StatTile(title: "W/kg", value: estFTP.map { String(format: "%.2f", $0 / max(weight, 30)) } ?? "–")
                    StatTile(title: "W′", value: cp.map { String(format: "%.1f", $0.wPrime / 1000) } ?? "–", unit: "kJ", info: .wPrime)
                }
                if let est = estFTP, abs(est - ftp) / ftp >= 0.03 {
                    Button("Use \(Int(est)) W as my FTP") { ftp = est.rounded() }
                        .buttonStyle(.bordered)
                    Text("Current FTP: \(Int(ftp)) W").font(.caption).foregroundStyle(.secondary)
                    Text("Then tap Settings → Recalculate to update past loads.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Running fitness

    private var runCard: some View {
        var best: (vdot: Double, label: String, date: Date)?
        for a in acts(in: window(90)) {
            for (i, t) in a.runBests.enumerated() where t > 0 && i >= 1 {
                if let v = RunAnalysis.vdot(distance: RunAnalysis.bestDistances[i], time: t), v > (best?.vdot ?? 0) {
                    best = (v, RunAnalysis.bestLabels[i], a.startDate)
                }
            }
        }
        return Card(title: "Running fitness", subtitle: windowLabel(90), info: .vdot) {
            if let best {
                HStack {
                    StatTile(title: "VDOT", value: String(format: "%.1f", best.vdot), info: .vdot)
                    VStack(alignment: .leading) {
                        Text("From your \(best.label)").font(.caption)
                        Text(best.date, format: .dateTime.month().day()).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("Race predictions").font(.subheadline.bold())
                ForEach([(5000.0, "5 km"), (10000, "10 km"), (21097.5, "Half marathon"), (42195, "Marathon")], id: \.1) { d, label in
                    LabeledContent(label, value: Fmt.duration(RunAnalysis.predictTime(distance: d, vdot: best.vdot))).font(.subheadline)
                }
                Text("Training paces (/km)").font(.subheadline.bold()).padding(.top, 4)
                ForEach([(0.66, "Easy"), (0.80, "Marathon"), (0.88, "Threshold"), (0.975, "Interval"), (1.05, "Repetition")], id: \.1) { f, label in
                    LabeledContent(label, value: Fmt.pace(RunAnalysis.trainingPace(vdot: best.vdot, fraction: f))).font(.subheadline)
                }
            } else {
                Text("Run at least 1 km with GPS in this period to estimate VDOT.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Aerobic efficiency

    private var efficiencyCard: some View {
        let pts = acts(in: window(365)).filter { $0.efficiency != nil && $0.movingTime >= 1800 }.suffix(200)
        return Card(title: "Aerobic efficiency", subtitle: windowLabel(365), info: .ef) {
            if pts.count >= 3 {
                Chart(Array(pts)) { a in
                    PointMark(x: .value("Date", a.startDate), y: .value("EF", a.efficiency!)).foregroundStyle(.teal)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 140)
            } else {
                Text("Needs a few sessions of 30+ minutes with heart rate.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}
