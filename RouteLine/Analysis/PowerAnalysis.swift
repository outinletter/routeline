import Foundation

enum PowerAnalysis {
    static let curveDurations = [1, 5, 10, 15, 30, 60, 120, 180, 300, 480, 600, 1200, 1800, 2700, 3600, 5400, 7200]

    static func label(_ d: Int) -> String {
        if d < 60 { return "\(d)s" }
        if d < 3600 { return "\(d / 60)m" }
        return String(format: "%gh", Double(d) / 3600)
    }

    static func index(of seconds: Int) -> Int? { curveDurations.firstIndex(of: seconds) }

    /// Best mean power for each duration (mean-maximal curve).
    static func meanMax(_ p: [Double], durations: [Int] = curveDurations) -> [Double] {
        var prefix = [0.0]
        prefix.reserveCapacity(p.count + 1)
        for v in p { prefix.append(prefix[prefix.count - 1] + v) }
        return durations.map { d in
            guard d <= p.count else { return 0 }
            var best = 0.0
            for i in d...p.count {
                let m = (prefix[i] - prefix[i - d]) / Double(d)
                if m > best { best = m }
            }
            return best
        }
    }

    /// Normalized Power: 30 s rolling average, 4th-power mean, 4th root.
    static func normalizedPower(_ p: [Double]) -> Double? {
        let r = Series.trailing(p, window: 30)
        guard r.count >= 30 else { return nil }
        let m4 = r.reduce(0) { $0 + pow($1, 4) } / Double(r.count)
        return pow(m4, 0.25)
    }

    /// Critical Power and W′ from the 3–20 min part of a power curve (work–time linear model).
    static func criticalPower(_ curve: [Double]) -> (cp: Double, wPrime: Double)? {
        var xs: [Double] = [], ys: [Double] = []
        for (i, d) in curveDurations.enumerated() where d >= 180 && d <= 1200 && i < curve.count && curve[i] > 0 {
            xs.append(Double(d)); ys.append(curve[i] * Double(d))
        }
        guard xs.count >= 3 else { return nil }
        let n = Double(xs.count)
        let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        var num = 0.0, den = 0.0
        for i in xs.indices { num += (xs[i] - mx) * (ys[i] - my); den += (xs[i] - mx) * (xs[i] - mx) }
        guard den > 0 else { return nil }
        let cp = num / den
        let w = my - cp * mx
        guard cp > 50, w > 2000, w < 60000 else { return nil }
        return (cp, w)
    }

    /// W′ balance (Skiba differential model), in joules per second of the ride.
    static func wPrimeBalance(_ p: [Double], cp: Double, wPrime: Double) -> [Double] {
        var w = wPrime
        var out: [Double] = []
        out.reserveCapacity(p.count)
        for v in p {
            if v < cp { w += (cp - v) * (wPrime - w) / wPrime } else { w -= v - cp }
            out.append(w)
        }
        return out
    }

    /// Aerobic decoupling (Pw:HR or Pace:HR), % drop of output/HR from first to second half.
    static func decoupling(output: [Double], hr: [Double]) -> Double? {
        let pairs = zip(output, hr).filter { $0.0 > 0 && $0.1 > 40 }
        guard pairs.count >= 1200 else { return nil }
        let half = pairs.count / 2
        func ratio(_ s: ArraySlice<(Double, Double)>) -> Double {
            let o = s.reduce(0) { $0 + $1.0 }, h = s.reduce(0) { $0 + $1.1 }
            return h > 0 ? o / h : 0
        }
        let r1 = ratio(pairs[..<half]), r2 = ratio(pairs[half...])
        guard r1 > 0 else { return nil }
        return (r1 - r2) / r1 * 100
    }
}

/// Approximate power-profile levels (W/kg, after Coggan's power profile chart for men).
enum PowerProfile {
    static let durations = [5, 60, 300, 1200]
    static let names = ["5 s", "1 min", "5 min", "FTP"]
    static let levels = ["Untrained", "Fair", "Moderate", "Good", "Very good", "Excellent", "Exceptional", "World class"]
    /// Lower bound of each level from "Fair" up, per duration.
    static let bounds: [[Double]] = [
        [12.0, 14.0, 16.0, 18.0, 19.9, 21.5, 23.0],
        [6.4, 7.2, 8.0, 8.8, 9.6, 10.4, 11.2],
        [3.3, 3.9, 4.5, 5.1, 5.7, 6.3, 7.0],
        [2.6, 3.2, 3.7, 4.2, 4.8, 5.3, 6.0],
    ]

    /// Continuous score 0…7 so different durations can be compared.
    static func score(_ wkg: Double, column c: Int) -> Double {
        let b = bounds[c]
        if wkg < b[0] { return max(0, wkg / b[0]) }
        for i in 0..<(b.count - 1) where wkg < b[i + 1] { return Double(i + 1) + (wkg - b[i]) / (b[i + 1] - b[i]) }
        return Double(b.count)
    }

    static func level(_ score: Double) -> String { levels[min(levels.count - 1, max(0, Int(score)))] }

    /// Rider type from which duration stands out most.
    static func phenotype(_ scores: [Double]) -> String {
        guard scores.count == 4, let top = scores.max(), let low = scores.min() else { return "–" }
        if top - low < 0.8 { return "All-rounder" }
        switch scores.firstIndex(of: top)! {
        case 0: return "Sprinter"
        case 1: return "Anaerobic / punchy"
        case 2: return "Pursuiter / climber"
        default: return "Time trialist / steady climber"
        }
    }
}
