import Foundation

struct DayLoad: Identifiable {
    var id: Date { date }
    let date: Date
    let load: Double
    let ctl: Double
    let atl: Double
    let tsb: Double
}

/// Banister impulse–response model (CTL 42 d, ATL 7 d) and workload ratio.
enum LoadModel {
    static func pmc(_ items: [(Date, Double)], through end: Date = .now) -> [DayLoad] {
        guard let first = items.map(\.0).min() else { return [] }
        let cal = Calendar.current
        var daily: [Date: Double] = [:]
        for (d, l) in items { daily[cal.startOfDay(for: d), default: 0] += l }
        var day = cal.startOfDay(for: first)
        let last = cal.startOfDay(for: end)
        var ctl = 0.0, atl = 0.0
        var out: [DayLoad] = []
        while day <= last {
            let l = daily[day] ?? 0
            let tsb = ctl - atl // form going into the day
            ctl += (l - ctl) / 42
            atl += (l - atl) / 7
            out.append(DayLoad(date: day, load: l, ctl: ctl, atl: atl, tsb: tsb))
            day = cal.date(byAdding: .day, value: 1, to: day)!
        }
        return out
    }

    /// Acute:chronic workload ratio (7 d vs 28 d weekly average).
    static func acwr(_ items: [(Date, Double)], end: Date = .now) -> Double? {
        let acute = items.filter { end.timeIntervalSince($0.0) < 7 * 86400 && $0.0 <= end }.reduce(0) { $0 + $1.1 }
        let chronic = items.filter { end.timeIntervalSince($0.0) < 28 * 86400 && $0.0 <= end }.reduce(0) { $0 + $1.1 } / 4
        guard chronic > 20 else { return nil }
        return acute / chronic
    }
}

/// One week of load statistics (Foster monotony/strain, CTL ramp, intensity split).
struct WeekLoad: Identifiable {
    var id: Date { start }
    let start: Date
    let load: Double
    let monotony: Double?   // mean daily load / SD (> 2 = little variation)
    let strain: Double?     // weekly load × monotony
    let ramp: Double        // CTL change over the week
    let lowShare: Double?   // share of time below the first threshold
    let sessions: Int
}

extension LoadModel {
    static func weeks(_ acts: [(date: Date, load: Double, zones: [Double])], count: Int = 12, end: Date = .now) -> [WeekLoad] {
        let cal = Calendar.current
        let pmc = pmc(acts.map { ($0.date, $0.load) }, through: end)
        let ctlByDay = Dictionary(uniqueKeysWithValues: pmc.map { ($0.date, $0.ctl) })
        guard let thisWeek = cal.dateInterval(of: .weekOfYear, for: end)?.start else { return [] }
        return (0..<count).reversed().compactMap { k -> WeekLoad? in
            guard let start = cal.date(byAdding: .weekOfYear, value: -k, to: thisWeek),
                  let next = cal.date(byAdding: .day, value: 7, to: start) else { return nil }
            let inWeek = acts.filter { $0.date >= start && $0.date < next }
            var daily = [Double](repeating: 0, count: 7)
            for a in inWeek { daily[min(6, max(0, cal.dateComponents([.day], from: start, to: a.date).day ?? 0))] += a.load }
            let total = daily.reduce(0, +)
            let sd = Series.std(daily)
            let mono: Double? = total > 0 && sd > 0 ? (total / 7) / sd : nil
            let lastDay = min(cal.date(byAdding: .day, value: 6, to: start)!, cal.startOfDay(for: end))
            let before = cal.date(byAdding: .day, value: -1, to: start)!
            let ramp = (ctlByDay[cal.startOfDay(for: lastDay)] ?? 0) - (ctlByDay[before] ?? 0)
            let z = inWeek.reduce(into: [0.0, 0.0, 0.0]) { acc, a in for i in 0..<min(3, a.zones.count) { acc[i] += a.zones[i] } }
            let zt = z.reduce(0, +)
            return WeekLoad(start: start, load: total, monotony: mono, strain: mono.map { total * $0 },
                            ramp: ramp, lowShare: zt > 0 ? z[0] / zt : nil, sessions: inWeek.count)
        }
    }
}
