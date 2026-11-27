import Foundation

/// Groups activities that follow the same route (start, end, length and shape).
enum CourseMatcher {
    @MainActor
    static func match(_ a: Activity, among candidates: [Activity]) -> String? {
        let r = a.route
        guard r.count >= 10, a.distance > 500 else { return nil }
        let sig = signature(r)
        for c in candidates where c.sportRaw == a.sportRaw && c.uid != a.uid {
            guard abs(c.distance - a.distance) / a.distance < 0.08 else { continue }
            let cr = c.route
            guard cr.count >= 10,
                  dist(r[0], cr[0]) < 300,
                  dist(r[r.count - 1], cr[cr.count - 1]) < 300 else { continue }
            if frechet(sig, signature(cr)) < 200 {
                if c.courseID == nil { c.courseID = c.uid }
                return c.courseID
            }
        }
        return nil
    }

    static func dist(_ a: [Double], _ b: [Double]) -> Double { Series.haversine(a[0], a[1], b[0], b[1]) }

    /// Resamples a route to `points` positions evenly spaced by distance.
    static func signature(_ r: [[Double]], points: Int = 30) -> [[Double]] {
        var cum = [0.0]
        for i in 1..<r.count { cum.append(cum[i - 1] + dist(r[i - 1], r[i])) }
        let total = cum[cum.count - 1]
        guard total > 0 else { return r }
        var out: [[Double]] = []
        var j = 0
        for k in 0..<points {
            let target = total * Double(k) / Double(points - 1)
            while j < cum.count - 2 && cum[j + 1] < target { j += 1 }
            let seg = cum[j + 1] - cum[j]
            let f = seg > 0 ? (target - cum[j]) / seg : 0
            out.append([r[j][0] + (r[j + 1][0] - r[j][0]) * f, r[j][1] + (r[j + 1][1] - r[j][1]) * f])
        }
        return out
    }

    /// Discrete Fréchet distance in meters.
    static func frechet(_ a: [[Double]], _ b: [[Double]]) -> Double {
        let n = a.count, m = b.count
        var ca = [[Double]](repeating: [Double](repeating: 0, count: m), count: n)
        for i in 0..<n {
            for j in 0..<m {
                let d = dist(a[i], b[j])
                if i == 0 && j == 0 { ca[i][j] = d }
                else if i == 0 { ca[i][j] = max(ca[i][j - 1], d) }
                else if j == 0 { ca[i][j] = max(ca[i - 1][j], d) }
                else { ca[i][j] = max(min(ca[i - 1][j], ca[i - 1][j - 1], ca[i][j - 1]), d) }
            }
        }
        return ca[n - 1][m - 1]
    }
}
