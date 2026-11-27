import Foundation
import CoreLocation

struct PeriodStats {
    var count = 0
    var distance = 0.0
    var time = 0.0
    var load = 0.0
    var elevation = 0.0
    var avgSpeed = 0.0
    var avgHR: Double?
    var avgNP: Double?

    init(_ a: [Activity]) {
        count = a.count
        distance = a.reduce(0) { $0 + $1.distance }
        time = a.reduce(0) { $0 + $1.movingTime }
        load = a.reduce(0) { $0 + $1.load }
        elevation = a.reduce(0) { $0 + $1.elevationGain }
        avgSpeed = time > 0 ? distance / time : 0
        avgHR = Series.mean(a.compactMap(\.avgHR))
        avgNP = Series.mean(a.compactMap(\.normalizedPower))
    }
}

struct PREvent: Identifiable {
    let id = UUID()
    let date: Date
    let label: String
    let value: String
    let improvement: String
    let uid: String
}

struct Climb: Identifiable {
    let id: Int
    let startKm: Double
    let length: Double
    let gain: Double
    let grade: Double
    let duration: Double
    var vam: Double { duration > 0 ? gain / (duration / 3600) : 0 }
}

struct RouteSegment: Identifiable {
    let id: Int
    let coords: [CLLocationCoordinate2D]
    let value: Double
}

struct FatigueBlock: Identifiable {
    var id: Int { minute }
    let minute: Int
    let percent: Double
}

struct Split: Identifiable {
    let id: Int
    let startKm: Double
    let length: Double
    let grade: Double
    let time: Double
}

struct ExploreMonth: Identifiable {
    var id: Date { month }
    let month: Date
    var newKm: Double
    var repeatKm: Double
}

enum Analytics {
    // MARK: 3. Personal-record timeline

    static func prTimeline(_ acts: [Activity]) -> [PREvent] {
        var bestP: [Int: Double] = [:]
        var bestR: [Int: Double] = [:]
        var out: [PREvent] = []
        for a in acts.sorted(by: { $0.startDate < $1.startDate }) {
            if a.sport == .ride {
                for secs in [5, 60, 300, 1200, 3600] {
                    guard let i = PowerAnalysis.index(of: secs), i < a.powerCurve.count, a.powerCurve[i] > 0 else { continue }
                    let v = a.powerCurve[i]
                    if let prev = bestP[i] {
                        if v > prev {
                            out.append(PREvent(date: a.startDate, label: "\(PowerAnalysis.label(secs)) power",
                                               value: "\(Int(v)) W", improvement: "+\(Int(v - prev)) W", uid: a.uid))
                            bestP[i] = v
                        }
                    } else { bestP[i] = v }
                }
            } else {
                for i in 1..<RunAnalysis.bestDistances.count where i < a.runBests.count && a.runBests[i] > 0 {
                    let t = a.runBests[i]
                    if let prev = bestR[i] {
                        if t < prev {
                            out.append(PREvent(date: a.startDate, label: RunAnalysis.bestLabels[i],
                                               value: Fmt.duration(t), improvement: "−\(Fmt.duration(prev - t))", uid: a.uid))
                            bestR[i] = t
                        }
                    } else { bestR[i] = t }
                }
            }
        }
        return out.reversed()
    }

    // MARK: 18. Climb detection

    static func climbs(_ s: [Sample]) -> [Climb] {
        var d: [Double] = [], alt: [Double] = [], t: [Double] = []
        var next = 0.0
        for x in s {
            guard let dist = x.dist, let a = x.alt, dist >= next else { continue }
            d.append(dist); alt.append(a); t.append(x.t)
            next = dist + 50
        }
        guard d.count > 10 else { return [] }
        let h = Series.rolling(alt, window: 5)
        var out: [Climb] = []
        var i = 0
        while i < d.count - 1 {
            guard h[i + 1] > h[i] else { i += 1; continue }
            var peak = i
            var j = i + 1
            while j < d.count {
                if h[j] > h[peak] { peak = j } else if h[peak] - h[j] > 10 { break }
                j += 1
            }
            let gain = h[peak] - h[i]
            let len = d[peak] - d[i]
            if gain >= 30, len > 0, gain / len >= 0.03 {
                out.append(Climb(id: out.count, startKm: d[i] / 1000, length: len, gain: gain,
                                 grade: gain / len * 100, duration: t[peak] - t[i]))
                i = peak + 1
            } else {
                i += 1
            }
        }
        return out
    }

    // MARK: 6. When does the output/heart-rate ratio start to fade?

    static func fatigueCurve(output: [Double], hr: [Double]) -> (blocks: [FatigueBlock], onset: Int?) {
        guard output.count == hr.count, output.count >= 1800 else { return ([], nil) }
        var raw: [(Int, Double)] = []
        var start = 0
        while start + 300 <= output.count {
            var o = 0.0, h = 0.0, n = 0
            for k in start..<(start + 300) where output[k] > 0 && hr[k] > 40 { o += output[k]; h += hr[k]; n += 1 }
            if n > 150, h > 0 { raw.append((start / 60, o / h)) }
            start += 300
        }
        let base = raw.filter { $0.0 >= 5 && $0.0 < 20 }.map(\.1)
        guard let b = Series.mean(base), b > 0 else { return ([], nil) }
        let blocks = raw.map { FatigueBlock(minute: $0.0, percent: $0.1 / b * 100) }
        var onset: Int?
        if blocks.count > 1 {
            for k in 0..<(blocks.count - 1) where blocks[k].minute >= 20 && blocks[k].percent < 95 && blocks[k + 1].percent < 95 {
                onset = blocks[k].minute
                break
            }
        }
        return (blocks, onset)
    }

    // MARK: 20. Route colored by speed or heart rate

    static func segments(_ s: [Sample], count: Int = 80, metric: ([Sample]) -> Double?) -> [RouteSegment] {
        let pts = s.filter { $0.lat != nil && $0.lon != nil }
        guard pts.count > 10 else { return [] }
        let size = max(2, pts.count / count)
        var out: [RouteSegment] = []
        var i = 0
        while i < pts.count - 1 {
            let j = min(pts.count - 1, i + size)
            let chunk = Array(pts[i...j])
            if let v = metric(chunk) {
                out.append(RouteSegment(id: out.count,
                                        coords: chunk.map { CLLocationCoordinate2D(latitude: $0.lat!, longitude: $0.lon!) },
                                        value: v))
            }
            i = j
        }
        return out
    }

    static func speedOf(_ c: [Sample]) -> Double? {
        guard let a = c.first, let b = c.last, let d1 = a.dist, let d2 = b.dist, b.t > a.t else { return nil }
        return (d2 - d1) / (b.t - a.t)
    }

    static func hrOf(_ c: [Sample]) -> Double? { Series.mean(c.compactMap(\.hr).filter { $0 > 30 }) }

    // MARK: 17. New vs repeated roads (≈100 m grid cells)

    static func exploration(_ routes: [(date: Date, route: [[Double]])]) -> (months: [ExploreMonth], newShare: Double, cells: Int) {
        var seen = Set<Int64>()
        var months: [Date: ExploreMonth] = [:]
        var totalNew = 0, total = 0
        let cal = Calendar.current
        func key(_ lat: Double, _ lon: Double) -> Int64 {
            Int64((lat * 1000).rounded()) * 1_000_000 + Int64((lon * 1000).rounded() + 200_000)
        }
        for r in routes.sorted(by: { $0.date < $1.date }) where r.route.count > 1 {
            var cells = Set<Int64>()
            for k in 1..<r.route.count {
                let a = r.route[k - 1], b = r.route[k]
                let steps = max(1, Int(Series.haversine(a[0], a[1], b[0], b[1]) / 50))
                for s in 0...steps {
                    let f = Double(s) / Double(steps)
                    cells.insert(key(a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f))
                }
            }
            let fresh = cells.subtracting(seen).count
            seen.formUnion(cells)
            totalNew += fresh
            total += cells.count
            let m = cal.dateInterval(of: .month, for: r.date)!.start
            var e = months[m] ?? ExploreMonth(month: m, newKm: 0, repeatKm: 0)
            e.newKm += Double(fresh) * 0.1
            e.repeatKm += Double(cells.count - fresh) * 0.1
            months[m] = e
        }
        let list = months.values.sorted { $0.month < $1.month }
        return (list, total > 0 ? Double(totalNew) / Double(total) : 0, seen.count)
    }

    // MARK: 10. Correlation

    static func pearson(_ x: [Double], _ y: [Double]) -> Double? {
        guard x.count == y.count, x.count >= 5, let mx = Series.mean(x), let my = Series.mean(y) else { return nil }
        var num = 0.0, dx = 0.0, dy = 0.0
        for i in x.indices {
            num += (x[i] - mx) * (y[i] - my)
            dx += (x[i] - mx) * (x[i] - mx)
            dy += (y[i] - my) * (y[i] - my)
        }
        guard dx > 0, dy > 0 else { return nil }
        return num / sqrt(dx * dy)
    }

    /// Efficiency relative to the athlete's own average for that sport (100 = normal day).
    static func performanceIndex(_ a: Activity, sportMean: [String: Double]) -> Double? {
        guard let ef = a.efficiency, let m = sportMean[a.sportRaw], m > 0 else { return nil }
        return ef / m * 100
    }

    static func sportMeanEF(_ acts: [Activity]) -> [String: Double] {
        var out: [String: Double] = [:]
        for s in Sport.allCases {
            if let m = Series.mean(acts.filter { $0.sport == s }.compactMap(\.efficiency)) { out[s.rawValue] = m }
        }
        return out
    }

    // MARK: 11. Overreaching warning

    static func overtrainingWarning(wellness: [Wellness], acwr: Double?) -> String? {
        let cal = Calendar.current
        let cutoff = cal.date(byAdding: .day, value: -7, to: cal.startOfDay(for: .now))!
        let recent = wellness.filter { $0.date >= cutoff }
        let base = wellness.filter { $0.date < cutoff }
        var flags: [String] = []
        if let a = acwr, a > 1.3 { flags.append(String(format: "load jumped to %.1f× your usual", a)) }
        let bh = base.compactMap(\.hrv)
        if let r = Series.mean(recent.compactMap(\.hrv)), let m = Series.mean(bh), bh.count >= 14, r < m - Series.std(bh) {
            flags.append("7-day HRV is below your normal range")
        }
        if let r = Series.mean(recent.compactMap(\.restingHR)), let m = Series.mean(base.compactMap(\.restingHR)), r > m + 4 {
            flags.append(String(format: "resting HR is %.0f bpm above normal", r - m))
        }
        guard flags.count >= 2 else { return nil }
        return "Possible overreaching: " + flags.joined(separator: ", ") + ". Plan 2–3 easy days."
    }

    // MARK: 21. Form projection to race day

    static func project(from last: DayLoad?, days: Int, daily: Double, taperDays: Int, taperFactor: Double) -> [DayLoad] {
        var ctl = last?.ctl ?? 0, atl = last?.atl ?? 0
        let cal = Calendar.current
        var day = cal.startOfDay(for: .now)
        var out: [DayLoad] = []
        guard days > 0 else { return [] }
        for k in 1...days {
            day = cal.date(byAdding: .day, value: 1, to: day)!
            let l = (days - k) < taperDays ? daily * taperFactor : daily
            let tsb = ctl - atl
            ctl += (l - ctl) / 42
            atl += (l - atl) / 7
            out.append(DayLoad(date: day, load: l, ctl: ctl, atl: atl, tsb: tsb))
        }
        return out
    }

    // MARK: 23. Even-effort pacing plan over a course

    static func pacingPlan(_ s: [Sample], sport: Sport, target: Double) -> [Split] {
        guard let total = s.last?.dist, total > 1000, target > 0 else { return [] }
        let step = sport == .run ? 1000.0 : 5000.0
        var bounds: [Double] = Array(stride(from: 0, to: total, by: step))
        bounds.append(total)
        func alt(at d: Double) -> Double? {
            s.first { ($0.dist ?? 0) >= d && $0.alt != nil }?.alt
        }
        var raw: [(Double, Double, Double)] = [] // start, length, grade
        for k in 1..<bounds.count {
            let a = bounds[k - 1], b = bounds[k]
            let g = (alt(at: b) ?? 0) - (alt(at: a) ?? 0)
            raw.append((a, b - a, (b - a) > 0 ? g / (b - a) : 0))
        }
        let weights = raw.map { r -> Double in
            let factor = sport == .run ? RunAnalysis.minettiCost(r.2) / 3.6 : max(0.4, 1 + r.2 * 10)
            return factor * r.1
        }
        let sum = weights.reduce(0, +)
        guard sum > 0 else { return [] }
        return raw.enumerated().map { i, r in
            Split(id: i, startKm: r.0 / 1000, length: r.1, grade: r.2 * 100, time: target * weights[i] / sum)
        }
    }
}
