import Foundation

/// One row of the lap table: fixed-distance splits or detected hard efforts.
struct Lap: Identifiable, Sendable {
    let id: Int
    let start: Int      // seconds from start
    let duration: Int   // seconds
    let distance: Double
    let avgHR: Double?
    let avgPower: Double?
    let np: Double?
    let speed: Double?  // m/s
}

enum Laps {
    /// Splits every 1 km (run) or 5 km (ride).
    static func splits(_ s: [Sample], ride: Bool) -> [Lap] {
        let dist = Series.perSecond(s) { $0.dist }
        guard let total = dist.last, total > 0 else { return [] }
        let every = ride ? 5000.0 : 1000.0
        var laps: [Lap] = [], start = 0, mark = every
        for i in dist.indices where dist[i] >= mark || i == dist.count - 1 {
            if i - start >= 5 { laps.append(lap(s, from: start, to: i, id: laps.count)) }
            start = i; mark += every
            if mark > total + every { break }
        }
        return laps
    }

    /// Hard efforts: power above 105% FTP (ride) or speed above threshold (run),
    /// held for at least 30 s, with gaps under 10 s bridged.
    static func intervals(_ s: [Sample], ride: Bool, profile: Profile) -> [Lap] {
        let raw: [Double]
        let limit: Double
        if ride {
            raw = Series.perSecond(s) { $0.power }; limit = profile.ftp * 1.05
        } else {
            let d = Series.perSecond(s) { $0.dist }
            var v: [Double] = d.isEmpty ? [] : [0]
            for i in d.indices.dropFirst() { v.append(max(0, d[i] - d[i - 1])) }
            raw = v; limit = profile.thresholdSpeed * 0.98
        }
        let x = Series.rolling(raw, window: 10)
        guard x.count > 60, limit > 0 else { return [] }
        var out: [Lap] = [], i = 0
        while i < x.count {
            guard x[i] >= limit else { i += 1; continue }
            var j = i, below = 0
            while j + 1 < x.count {
                below = x[j + 1] < limit ? below + 1 : 0
                if below > 10 { break }
                j += 1
            }
            j -= below
            if j - i >= 30 { out.append(lap(s, from: i, to: j, id: out.count)) }
            i = j + 1
        }
        return out
    }

    /// Statistics for any second range, also used by the chart range selection.
    static func lap(_ s: [Sample], from a: Int, to b: Int, id: Int = 0) -> Lap {
        func slice(_ f: (Sample) -> Double?) -> ArraySlice<Double> {
            let v = Series.perSecond(s, f)
            guard !v.isEmpty else { return [] }
            let lo = min(max(a, 0), v.count - 1), hi = min(max(b, lo), v.count - 1)
            return v[lo...hi]
        }
        let hr = slice { $0.hr }.filter { $0 > 30 }
        let pw = Array(slice { $0.power })
        let d = slice { $0.dist }
        let dist = max(0, (d.last ?? 0) - (d.first ?? 0))
        let dur = max(1, b - a)
        return Lap(id: id, start: a, duration: dur, distance: dist,
                   avgHR: Series.mean(Array(hr)),
                   avgPower: pw.isEmpty ? nil : Series.mean(pw),
                   np: pw.count >= 60 ? PowerAnalysis.normalizedPower(pw) : nil,
                   speed: dist > 0 ? dist / Double(dur) : nil)
    }
}
