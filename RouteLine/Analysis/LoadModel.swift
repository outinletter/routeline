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
