import Foundation

enum RunAnalysis {
    static let bestDistances: [Double] = [400, 1000, 1609.34, 5000, 10000, 21097.5, 42195]
    static let bestLabels = ["400 m", "1 km", "1 mile", "5 km", "10 km", "Half marathon", "Marathon"]

    /// Fastest time (s) to cover each distance, from per-second cumulative distance.
    static func bestEfforts(_ dist: [Double]) -> [Double] {
        bestDistances.map { target in
            guard let total = dist.last, total >= target else { return 0 }
            var best = Double.infinity
            var i = 0
            for j in 0..<dist.count {
                while i + 1 < j && dist[j] - dist[i + 1] >= target { i += 1 }
                if dist[j] - dist[i] >= target { best = min(best, Double(j - i)) }
            }
            return best.isFinite ? best : 0
        }
    }

    /// Minetti (2002) metabolic cost of running on a grade, J/kg/m.
    static func minettiCost(_ grade: Double) -> Double {
        let i = max(-0.45, min(0.45, grade))
        return 155.4 * pow(i, 5) - 30.4 * pow(i, 4) - 43.3 * pow(i, 3) + 46.3 * i * i + 19.5 * i + 3.6
    }

    /// Grade-adjusted speed per second (flat-equivalent effort).
    static func gradeAdjusted(speed: [Double], altitude: [Double]) -> [Double] {
        guard altitude.count == speed.count, altitude.count > 30 else { return speed }
        let alt = Series.rolling(altitude, window: 15)
        var prefix = [0.0]
        for v in speed { prefix.append(prefix[prefix.count - 1] + v) }
        let w = 10
        return speed.indices.map { i in
            let a = max(0, i - w), b = min(speed.count - 1, i + w)
            let run = prefix[b + 1] - prefix[a]
            let grade = run > 5 ? (alt[b] - alt[a]) / run : 0
            return speed[i] * minettiCost(grade) / 3.6
        }
    }

    private static func vdotRaw(_ d: Double, _ t: Double) -> Double {
        let tm = t / 60
        let v = d / tm
        let vo2 = -4.60 + 0.182258 * v + 0.000104 * v * v
        let pct = 0.8 + 0.1894393 * exp(-0.012778 * tm) + 0.2989558 * exp(-0.1932605 * tm)
        return vo2 / pct
    }

    /// Jack Daniels VDOT from a performance.
    static func vdot(distance: Double, time: Double) -> Double? {
        guard distance >= 1000, time > 0 else { return nil }
        let r = vdotRaw(distance, time)
        return r.isFinite && r > 20 && r < 90 ? r : nil
    }

    /// Equivalent race time for a VDOT (bisection).
    static func predictTime(distance: Double, vdot: Double) -> Double {
        var lo = distance / 7, hi = distance / 1
        for _ in 0..<60 {
            let mid = (lo + hi) / 2
            if vdotRaw(distance, mid) > vdot { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }

    /// Pace (s/km) that corresponds to a fraction of VO2max for this VDOT.
    static func trainingPace(vdot: Double, fraction: Double) -> Double {
        let target = vdot * fraction
        let a = 0.000104, b = 0.182258, c = -(4.60 + target)
        let v = (-b + sqrt(b * b - 4 * a * c)) / (2 * a) // m/min
        return 60_000 / v
    }
}

extension RunAnalysis {
    /// Critical speed (m/s) and D′ (m) from best times between 1 km and 10 km: distance = CS × time + D′.
    static func criticalSpeed(bests: [Double]) -> (cs: Double, dPrime: Double)? {
        var xs: [Double] = [], ys: [Double] = []
        for i in 1...4 where i < bests.count && bests[i] > 0 { xs.append(bests[i]); ys.append(bestDistances[i]) }
        guard xs.count >= 3 else { return nil }
        let n = Double(xs.count), mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        var num = 0.0, den = 0.0
        for i in xs.indices { num += (xs[i] - mx) * (ys[i] - my); den += (xs[i] - mx) * (xs[i] - mx) }
        guard den > 0 else { return nil }
        let cs = num / den, d = my - cs * mx
        guard cs > 1.5, cs < 7, d > 0, d < 1000 else { return nil }
        return (cs, d)
    }
}
