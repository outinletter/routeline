import Foundation

enum Series {
    /// Resamples a field to one value per second, holding the last value across gaps.
    static func perSecond(_ samples: [Sample], _ value: (Sample) -> Double?) -> [Double] {
        guard let last = samples.last, samples.contains(where: { value($0) != nil }) else { return [] }
        let n = min(Int(last.t) + 1, 172_800)
        guard n > 1 else { return [] }
        var out = [Double](repeating: .nan, count: n)
        for s in samples {
            let i = Int(s.t)
            if i >= 0, i < n, let v = value(s), v.isFinite { out[i] = v }
        }
        var held = out.first(where: { !$0.isNaN }) ?? 0
        for i in 0..<n {
            if out[i].isNaN { out[i] = held } else { held = out[i] }
        }
        return out
    }

    static func mean(_ a: [Double]) -> Double? { a.isEmpty ? nil : a.reduce(0, +) / Double(a.count) }

    static func std(_ a: [Double]) -> Double {
        guard a.count > 1, let m = mean(a) else { return 0 }
        return sqrt(a.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(a.count - 1))
    }

    /// Centered moving average with the same length as the input.
    static func rolling(_ a: [Double], window: Int) -> [Double] {
        guard a.count > 1, window > 1 else { return a }
        var prefix = [0.0]
        prefix.reserveCapacity(a.count + 1)
        for v in a { prefix.append(prefix[prefix.count - 1] + v) }
        let h = window / 2
        return a.indices.map { i in
            let lo = max(0, i - h), hi = min(a.count, i + h + 1)
            return (prefix[hi] - prefix[lo]) / Double(hi - lo)
        }
    }

    /// Trailing moving average (used for Normalized Power).
    static func trailing(_ a: [Double], window: Int) -> [Double] {
        guard a.count >= window else { return [] }
        var out: [Double] = []
        out.reserveCapacity(a.count - window + 1)
        var sum = a[0..<window].reduce(0, +)
        out.append(sum / Double(window))
        for i in window..<a.count {
            sum += a[i] - a[i - window]
            out.append(sum / Double(window))
        }
        return out
    }

    static func downsampleStep(_ count: Int, to maxCount: Int) -> Int { max(1, count / maxCount) }

    static func haversine(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6_371_000.0
        let dLat = (lat2 - lat1) * .pi / 180, dLon = (lon2 - lon1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }
}
