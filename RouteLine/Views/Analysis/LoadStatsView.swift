import SwiftUI
import SwiftData
import Charts

/// Weekly load table (monotony, strain, ramp, 80/20) and a daily load calendar.
struct LoadStatsView: View {
    @Query(sort: \Activity.startDate) private var activities: [Activity]

    private var weeks: [WeekLoad] {
        LoadModel.weeks(activities.map { ($0.startDate, $0.load, $0.zoneTimes) })
    }

    var body: some View {
        let w = weeks
        ScrollView {
            VStack(spacing: 16) {
                if let last = w.last { summaryCard(last) }
                calendarCard
                rampCard(w)
                tableCard(w)
            }
            .padding()
        }
        .navigationTitle("Training load")
    }

    private func summaryCard(_ k: WeekLoad) -> some View {
        Card(title: "This week") {
            LazyVGrid(columns: metricColumns, spacing: 8) {
                StatTile(title: "Load", value: Fmt.int(k.load))
                StatTile(title: "Monotony", value: k.monotony.map { String(format: "%.1f", $0) } ?? "–")
                StatTile(title: "Strain", value: Fmt.int(k.strain))
                StatTile(title: "Fitness ramp", value: String(format: "%+.1f", k.ramp), unit: "/wk")
                StatTile(title: "Easy share", value: Fmt.int(k.lowShare.map { $0 * 100 }), unit: "%")
            }
            Text(advice(k)).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func advice(_ k: WeekLoad) -> String {
        var notes: [String] = []
        if let m = k.monotony, m > 2 { notes.append("Monotony above 2: make easy days easier and hard days harder.") }
        if k.ramp > 8 { notes.append("Fitness is rising faster than 8 a week, which raises injury and illness risk.") }
        if let l = k.lowShare, l < 0.7, k.sessions >= 3 { notes.append("Less than 70% of time was easy; most endurance plans aim for about 80%.") }
        return notes.isEmpty ? "Load pattern looks balanced. Monotony under 2, ramp 3–8 a week and about 80% easy time are common targets." : notes.joined(separator: " ")
    }

    private struct DayCell: Identifiable { let id: Date; let load: Double }

    private var calendarCard: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let weekStart = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let first = cal.date(byAdding: .weekOfYear, value: -5, to: weekStart)!
        var byDay: [Date: Double] = [:]
        for a in activities where a.startDate >= first { byDay[cal.startOfDay(for: a.startDate), default: 0] += a.load }
        let days = (0..<42).map { i -> DayCell in
            let d = cal.date(byAdding: .day, value: i, to: first)!
            return DayCell(id: d, load: d > today ? -1 : byDay[d] ?? 0)
        }
        let maxLoad = max(days.map(\.load).max() ?? 1, 1)
        let symbols = cal.veryShortWeekdaySymbols
        let order = (0..<7).map { symbols[(cal.firstWeekday - 1 + $0) % 7] }
        return Card(title: "Daily load", subtitle: "Last 6 weeks") {
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                GridRow { ForEach(order.indices, id: \.self) { Text(order[$0]).font(.caption2).foregroundStyle(.secondary) }; Text("Week").font(.caption2).foregroundStyle(.secondary) }
                ForEach(0..<6, id: \.self) { r in
                    GridRow {
                        ForEach(0..<7, id: \.self) { c in
                            let d = days[r * 7 + c]
                            RoundedRectangle(cornerRadius: 4)
                                .fill(d.load < 0 ? Color.clear : d.load == 0 ? Color.secondary.opacity(0.12) : Color.orange.opacity(0.25 + 0.75 * d.load / maxLoad))
                                .frame(height: 30)
                                .overlay { if d.load > 0 { Text(Fmt.int(d.load)).font(.caption2.monospacedDigit()) } }
                        }
                        Text(Fmt.int(days[(r * 7)..<(r * 7 + 7)].map { max($0.load, 0) }.reduce(0, +)))
                            .font(.caption.monospacedDigit()).frame(minWidth: 36, alignment: .trailing)
                    }
                }
            }
        }
    }

    private func rampCard(_ w: [WeekLoad]) -> some View {
        Card(title: "Weekly load and strain") {
            Chart(w) { k in
                BarMark(x: .value("Week", k.start, unit: .weekOfYear), y: .value("Load", k.load)).foregroundStyle(.orange)
                if let s = k.strain {
                    LineMark(x: .value("Week", k.start, unit: .weekOfYear), y: .value("Strain", s / 2)).foregroundStyle(.purple)
                }
            }
            .frame(height: 180)
            Text("Bars: weekly load. Line: strain (÷2 to share the axis).").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func tableCard(_ w: [WeekLoad]) -> some View {
        Card(title: "Weekly table", subtitle: "Last 12 weeks") {
            Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    Text("Week").gridColumnAlignment(.leading)
                    Text("Load"); Text("Mono"); Text("Ramp"); Text("Easy")
                }
                .font(.caption).foregroundStyle(.secondary)
                ForEach(w.reversed()) { k in
                    GridRow {
                        Text(k.start.formatted(.dateTime.month(.abbreviated).day())).gridColumnAlignment(.leading)
                        Text(Fmt.int(k.load))
                        Text(k.monotony.map { String(format: "%.1f", $0) } ?? "–").foregroundStyle((k.monotony ?? 0) > 2 ? .red : .primary)
                        Text(String(format: "%+.1f", k.ramp)).foregroundStyle(k.ramp > 8 ? .red : .primary)
                        Text(k.lowShare.map { "\(Int($0 * 100))%" } ?? "–")
                    }
                    .font(.subheadline.monospacedDigit())
                }
            }
        }
    }
}
