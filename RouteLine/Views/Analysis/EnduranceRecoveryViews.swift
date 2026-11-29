import SwiftUI
import SwiftData
import Charts

// MARK: - B. Endurance and efficiency (5, 7, 8)

struct EnduranceView: View {
    @Query(sort: \Activity.startDate) private var activities: [Activity]
    @Environment(PeriodStore.self) private var period
    @State private var sport: Sport = .ride

    private var list: [Activity] {
        let w = period.interval ?? DateInterval(start: .distantPast, end: .distantFuture)
        return activities.filter { $0.sport == sport && w.contains($0.startDate) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PeriodBar()
                SportFilter(sport: $sport)
                aerobicCard
                driftCard
                if sport == .run { strideCard }
                temperatureCard
            }
            .padding()
        }
        .navigationTitle("Endurance")
    }

    private var aerobicCard: some View {
        let pts = list.filter { $0.aerobicOutput != nil }
        let ride = sport == .ride
        return Card(title: ride ? "Power at aerobic heart rate (W)" : "Pace at aerobic heart rate (min/km)", info: .ef) {
            if pts.count < 3 {
                Text("Needs sessions with at least 5 minutes at 80–88% of threshold heart rate.").font(.footnote).foregroundStyle(.secondary)
            } else {
                Chart(pts) { a in
                    let v = ride ? a.aerobicOutput! : 1000 / a.aerobicOutput! / 60
                    PointMark(x: .value("Date", a.startDate), y: .value("Value", v)).foregroundStyle(.teal)
                }
                .chartYScale(domain: .automatic(includesZero: false, reversed: !ride))
                .frame(height: 170)
                Text("Same heart rate, more \(ride ? "power" : "speed") over time = a stronger aerobic base.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var driftCard: some View {
        let pts = list.filter { $0.decoupling != nil }
        return Card(title: "Heart-rate drift per session (%)", info: .decoupling) {
            if pts.count < 3 {
                Text("Needs steady sessions of 20+ minutes with heart rate.").font(.footnote).foregroundStyle(.secondary)
            } else {
                Chart {
                    RuleMark(y: .value("Limit", 5)).foregroundStyle(.secondary).lineStyle(StrokeStyle(dash: [4]))
                    ForEach(pts) { a in
                        PointMark(x: .value("Date", a.startDate), y: .value("%", a.decoupling!))
                            .foregroundStyle(a.decoupling! <= 5 ? Color.green : Color.orange)
                    }
                }
                .frame(height: 150)
                Text("Points under the dashed 5% line: you held output without heart rate creeping up. Open an activity to see when fatigue started.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private struct StridePoint: Identifiable { let id: String; let date: Date; let spm: Double; let stride: Double }

    private var strideCard: some View {
        let pts: [StridePoint] = list.compactMap { a in
            guard let c = a.avgCadence, c > 0, a.avgSpeed > 0 else { return nil }
            let spm = c < 120 ? c * 2 : c
            return StridePoint(id: a.uid, date: a.startDate, spm: spm, stride: a.avgSpeed * 60 / spm)
        }
        return Card(title: "Cadence and stride length") {
            if pts.count < 3 {
                Text("Needs runs with cadence data (watch or foot pod).").font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("Cadence (steps/min)").font(.caption).foregroundStyle(.secondary)
                Chart(pts) { p in PointMark(x: .value("Date", p.date), y: .value("spm", p.spm)).foregroundStyle(.purple) }
                    .chartYScale(domain: .automatic(includesZero: false)).frame(height: 120)
                Text("Stride length (m)").font(.caption).foregroundStyle(.secondary)
                Chart(pts) { p in PointMark(x: .value("Date", p.date), y: .value("m", p.stride)).foregroundStyle(.indigo) }
                    .chartYScale(domain: .automatic(includesZero: false)).frame(height: 120)
                Text("Speed = cadence × stride. Getting faster with the same cadence means a longer, stronger stride.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var temperatureCard: some View {
        let mean = Series.mean(list.compactMap(\.efficiency)) ?? 0
        let buckets = Dictionary(grouping: list.filter { $0.avgTemp != nil && $0.efficiency != nil }) {
            Int(($0.avgTemp! / 5).rounded(.down)) * 5
        }
        let rows: [(Int, Double, Int)] = buckets.keys.sorted().compactMap { k in
            guard mean > 0, let m = Series.mean(buckets[k]!.map { $0.efficiency! }) else { return nil }
            return (k, m / mean * 100, buckets[k]!.count)
        }
        return Card(title: "Efficiency by temperature") {
            if rows.count < 2 {
                Text("Needs activities with temperature (Garmin/Wahoo FIT files or Apple Watch outdoor workouts).")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Chart(rows, id: \.0) { r in
                    BarMark(x: .value("°C", "\(r.0)°"), y: .value("%", r.1 - 100))
                        .foregroundStyle(r.1 >= 100 ? Color.green : Color.orange)
                        .annotation(position: r.1 >= 100 ? .top : .bottom) { Text("\(r.2)").font(.caption2).foregroundStyle(.secondary) }
                }
                .frame(height: 160)
                Text("Each bar is a 5 °C band. Height shows efficiency vs your average (0 = normal); the small number is the session count. Expect a dip in heat.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - C. Recovery (9, 10, 11)

struct RecoveryView: View {
    @Query(sort: \Activity.startDate) private var activities: [Activity]
    @Environment(WellnessStore.self) private var wellness
    @AppStorage(ProfileKey.healthConnected) private var healthConnected = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if !healthConnected {
                    Card(title: "Connect Apple Health") {
                        Text("HRV, resting heart rate and sleep come from Apple Health. Import from Apple Health in Settings first.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                warningCard
                trendCard
                sleepCard
            }
            .padding()
        }
        .navigationTitle("Recovery")
        .task { if healthConnected && wellness.days.count < 100 { await wellness.refresh(days: 180) } }
    }

    private var warningCard: some View {
        let loads = activities.map { ($0.startDate, $0.load) }
        let warning = Analytics.overtrainingWarning(wellness: wellness.days, acwr: LoadModel.acwr(loads))
        return Card(title: "Overreaching check", info: .acwr) {
            Label(warning ?? "No warning signs: load, HRV and resting heart rate are within your normal range.",
                  systemImage: warning == nil ? "checkmark.seal" : "exclamationmark.triangle")
                .foregroundStyle(warning == nil ? Color.green : Color.orange)
                .font(.subheadline)
        }
    }

    private var trendCard: some View {
        let days = wellness.days
        let cal = Calendar.current
        let start = days.first?.date ?? cal.date(byAdding: .day, value: -60, to: .now)!
        let loads = Dictionary(grouping: activities.filter { $0.startDate >= start }) { cal.startOfDay(for: $0.startDate) }
            .map { ($0.key, $0.value.reduce(0) { $0 + $1.load }) }
        return Card(title: "Recovery trends") {
            if days.isEmpty {
                Text("No recovery data yet.").font(.footnote).foregroundStyle(.secondary)
            } else {
                bandChart("HRV (ms)", days.compactMap { d in d.hrv.map { (d.date, $0) } }, .teal, highIsGood: true)
                bandChart("Resting HR (bpm)", days.compactMap { d in d.restingHR.map { (d.date, $0) } }, .red, highIsGood: false)
                Text("Shaded band: your normal range (30-day average ± 1 SD). Dots: daily values; the line is the 7-day average. Red dots are outside the band in the unfavourable direction.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Sleep (h)").font(.caption).foregroundStyle(.secondary)
                Chart(days.filter { $0.sleepHours != nil }) { d in
                    BarMark(x: .value("Day", d.date, unit: .day), y: .value("h", d.sleepHours!)).foregroundStyle(.indigo)
                }
                .frame(height: 90)
                Text("Training load").font(.caption).foregroundStyle(.secondary)
                Chart(loads, id: \.0) { l in
                    BarMark(x: .value("Day", l.0, unit: .day), y: .value("Load", l.1)).foregroundStyle(.orange)
                }
                .frame(height: 90)
            }
        }
    }

    private struct BandPoint: Identifiable {
        var id: Date { date }
        let date: Date, value: Double, avg7: Double, lo: Double?, hi: Double?
        var z: Double?
    }

    /// Daily value, 7-day average and a trailing 30-day ±1 SD normal band (Plews-style HRV monitoring).
    private func bandPoints(_ pts: [(Date, Double)]) -> [BandPoint] {
        let s = pts.sorted { $0.0 < $1.0 }
        return s.indices.map { i in
            let d = s[i].0
            let last7 = s[...i].filter { d.timeIntervalSince($0.0) < 7 * 86400 }.map(\.1)
            let base = s[..<i].filter { d.timeIntervalSince($0.0) <= 30 * 86400 }.map(\.1)
            var lo: Double?, hi: Double?, z: Double?
            if base.count >= 7, let m = Series.mean(base) {
                let sd = Series.std(base)
                lo = m - sd; hi = m + sd
                if sd > 0 { z = (s[i].1 - m) / sd }
            }
            return BandPoint(date: d, value: s[i].1, avg7: Series.mean(last7) ?? s[i].1, lo: lo, hi: hi, z: z)
        }
    }

    private func bandChart(_ title: String, _ raw: [(Date, Double)], _ color: Color, highIsGood: Bool) -> some View {
        let pts = bandPoints(raw)
        let latestZ = pts.last?.z
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let z = latestZ {
                    let bad = highIsGood ? z < -1 : z > 1
                    Text(String(format: "Today z %+.1f", z)).font(.caption.monospacedDigit()).foregroundStyle(bad ? .red : .secondary)
                }
            }
            Chart(pts) { p in
                if let lo = p.lo, let hi = p.hi {
                    AreaMark(x: .value("Day", p.date, unit: .day), yStart: .value("lo", lo), yEnd: .value("hi", hi))
                        .foregroundStyle(color.opacity(0.15))
                }
                LineMark(x: .value("Day", p.date, unit: .day), y: .value("7-day", p.avg7)).foregroundStyle(color)
                let bad = p.z.map { highIsGood ? $0 < -1 : $0 > 1 } ?? false
                PointMark(x: .value("Day", p.date, unit: .day), y: .value("v", p.value))
                    .symbolSize(14).foregroundStyle(bad ? .red : color.opacity(0.6))
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 110)
        }
    }

    private func miniChart(_ title: String, _ pts: [(Date, Double)], _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Chart(pts, id: \.0) { p in
                LineMark(x: .value("Day", p.0, unit: .day), y: .value("v", p.1)).foregroundStyle(color)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 90)
        }
    }

    private struct SleepPoint: Identifiable { let id: String; let sleep: Double; let index: Double }

    private var sleepCard: some View {
        let cal = Calendar.current
        let sleepByDay = Dictionary(wellness.days.compactMap { d in d.sleepHours.map { (d.date, $0) } }, uniquingKeysWith: { a, _ in a })
        let means = Analytics.sportMeanEF(activities)
        let pts: [SleepPoint] = activities.compactMap { a in
            guard let s = sleepByDay[cal.startOfDay(for: a.startDate)], let p = Analytics.performanceIndex(a, sportMean: means) else { return nil }
            return SleepPoint(id: a.uid, sleep: s, index: p)
        }
        let r = Analytics.pearson(pts.map(\.sleep), pts.map(\.index))
        return Card(title: "Sleep vs same-day performance") {
            if pts.count < 5 {
                Text("Needs at least 5 activities with sleep data the night before.").font(.footnote).foregroundStyle(.secondary)
            } else {
                Chart(pts) { p in
                    PointMark(x: .value("Sleep h", p.sleep), y: .value("Efficiency %", p.index)).foregroundStyle(.indigo)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 170)
                Text(sleepMessage(r)).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func sleepMessage(_ r: Double?) -> String {
        guard let r else { return "Not enough variation to measure a link yet." }
        let s = String(format: "Correlation %.2f. ", r)
        if r > 0.3 { return s + "More sleep clearly goes with better sessions for you." }
        if r > 0.1 { return s + "A weak positive link between sleep and performance." }
        if r < -0.1 { return s + "No benefit visible yet — other factors dominate." }
        return s + "No clear link so far."
    }
}
