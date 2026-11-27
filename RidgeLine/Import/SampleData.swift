import Foundation

/// Demo activities on real Han River bike paths (coordinates from the
/// Ministry of the Interior and Safety national bike route DB, bundled in SampleCourses.json):
/// short Han River courses for weekday sessions and national-route sections for weekend long rides,
/// two years of training with seasons, recovery weeks and gradual improvement,
/// so weekly, monthly and yearly stats, records, course history and the heatmap all have enough to show.
enum SampleData {
    static let source = "Sample"
    static let attribution = "Route coordinates: 행정안전부 자전거길 DB (data.go.kr, 2024-02-29), free to use"

    typealias Course = (lat: [Double], lon: [Double], cum: [Double])
    private struct Bundled: Decodable {
        struct Course: Decodable { let name: String; let sport: String; let kind: String?; let coords: [[Double]] }
        let courses: [Course]
    }

    /// Real courses from the bundle for one sport, as cumulative-distance polylines.
    static func bundledCourses(_ sport: Sport, long: Bool = false) -> [(name: String, course: Course)] {
        guard let url = Bundle.main.url(forResource: "SampleCourses", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let b = try? JSONDecoder().decode(Bundled.self, from: data) else { return [] }
        return b.courses.filter { $0.sport == sport.rawValue && ($0.kind == "long") == long && $0.coords.count > 1 }.map { c in
            var lat: [Double] = [], lon: [Double] = [], cum: [Double] = []
            for p in c.coords {
                if let la = lat.last, let lo = lon.last { cum.append(cum.last! + Series.haversine(la, lo, p[0], p[1])) } else { cum.append(0) }
                lat.append(p[0]); lon.append(p[1])
            }
            return (c.name, (lat, lon, cum))
        }
    }

    private struct RNG {
        var state: UInt64
        mutating func next() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
        mutating func noise(_ amp: Double) -> Double { (next() * 2 - 1) * amp }
    }

    private static func position(_ h: Course, at d: Double, hint: inout Int) -> (Double, Double) {
        let total = h.cum.last!
        let dd = d.truncatingRemainder(dividingBy: total)
        if dd < h.cum[hint] { hint = 0 }
        while hint < h.cum.count - 2 && h.cum[hint + 1] < dd { hint += 1 }
        let seg = h.cum[hint + 1] - h.cum[hint]
        let f = seg > 0 ? (dd - h.cum[hint]) / seg : 0
        return (h.lat[hint] + (h.lat[hint + 1] - h.lat[hint]) * f, h.lon[hint] + (h.lon[hint + 1] - h.lon[hint]) * f)
    }

    /// Synthetic: a 25 m bump at 30% of the course (a bridge ramp) on otherwise flat riverside paths.
    private static func altitude(_ d: Double, total: Double) -> Double {
        let x = d.truncatingRemainder(dividingBy: total)
        return 12 + 25 * exp(-pow((x - 0.3 * total) / (total * 0.04), 2))
    }

    private static func simulate(sport: Sport, start: Date, course: Course,
                                 name: String, baseSpeed: Double, temp: Double, rng: inout RNG, index: Int) -> ParsedActivity {
        let total = course.cum.last!
        let dt = 5.0 // one sample every 5 s keeps two years of data small; analysis resamples to 1 Hz
        var samples: [Sample] = []
        var d = 0.0, t = 0.0, hr = sport == .ride ? 95.0 : 100.0, hint = 0
        var speedNoise = 0.0
        let fatigueRate = sport == .ride ? 0.025 : 0.04 // bpm per minute of cardiac drift
        while d < total {
            let alt = altitude(d, total: total)
            let grade = (altitude(d + 20, total: total) - alt) / 20
            speedNoise = speedNoise * 0.8 + rng.noise(0.3)
            var v = baseSpeed * (1 - grade * (sport == .ride ? 6 : 3)) + speedNoise
            if t < 120 { v *= 0.6 + 0.4 * t / 120 } // warm-up
            v = max(v, sport == .ride ? 3 : 1.8)
            let (la, lo) = position(course, at: d, hint: &hint)
            var s = Sample(t: t, lat: la, lon: lo, alt: alt + rng.noise(0.4), dist: d, temp: temp)
            s.speed = v
            let target: Double
            if sport == .ride {
                let p = max(0, 0.28 * v * v * v + 75 * 9.81 * v * (grade + 0.005) + rng.noise(18))
                s.power = p.rounded()
                s.cadence = (84 + rng.noise(4)).rounded()
                target = 92 + 0.32 * p + fatigueRate * t / 60
            } else {
                s.cadence = (84 + rng.noise(2)).rounded() // strides per minute, as Garmin records
                target = 96 + 13 * v + grade * 250 + fatigueRate * t / 60
            }
            hr += (target - hr) / (25 / dt)
            s.hr = (hr + rng.noise(1.5)).rounded()
            samples.append(s)
            d += v * dt
            t += dt
        }
        return ParsedActivity(sport: sport, name: name, startDate: start, samples: samples, source: source,
                              externalID: "sample-han-\(sport.rawValue)-\(index)", temperature: temp)
    }

    static func make(now: Date = .now) -> [ParsedActivity] {
        var rng = RNG(state: 2026)
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let shortRides = bundledCourses(.ride), runs = bundledCourses(.run), longRides = bundledCourses(.ride, long: true)
        guard !shortRides.isEmpty, !runs.isEmpty else { return [] }
        var out: [ParsedActivity] = []
        let days = 730
        var counter = (ride: 0, run: 0, long: 0)

        for daysAgo in stride(from: days, through: 0, by: -1) {
            let day = cal.date(byAdding: .day, value: -daysAgo, to: today)!
            let weekday = cal.component(.weekday, from: day) // 1 = Sunday
            let month = cal.component(.month, from: day)
            let progress = Double(days - daysAgo) / Double(days)
            let winter = [12, 1, 2].contains(month)
            let season = sin(Double(cal.ordinality(of: .day, in: .year, for: day) ?? 1) / 365 * 2 * .pi - .pi / 2) // −1 in Jan, +1 in Jul
            let temp = 12 - 14 * cos(Double(cal.ordinality(of: .day, in: .year, for: day) ?? 1) / 365 * 2 * .pi) + rng.noise(3)
            let recoveryWeek = (daysAgo / 7) % 4 == 0
            // Fitness: steady gain over two years, a little lost every winter.
            let fitness = progress * 0.9 + 0.1 * season

            func at(_ hour: Int, _ minute: Int) -> Date {
                cal.date(byAdding: .minute, value: hour * 60 + minute + Int(rng.next() * 25), to: day)!
            }
            func skip(_ base: Double) -> Bool { rng.next() < base + (winter ? 0.3 : 0) + (recoveryWeek ? 0.25 : 0) }

            switch weekday {
            case 3, 5: // Tue, Thu evening run
                if skip(0.12) { continue }
                let c = runs[counter.run % runs.count]; counter.run += 1
                out.append(simulate(sport: .run, start: at(18, 30), course: c.course, name: c.name,
                                    baseSpeed: 2.95 + fitness * 0.4 + rng.noise(0.06), temp: temp, rng: &rng, index: counter.run))
            case 4: // Wed morning short ride
                if skip(0.15) { continue }
                let c = shortRides[counter.ride % shortRides.count]; counter.ride += 1
                out.append(simulate(sport: .ride, start: at(6, 40), course: c.course, name: c.name,
                                    baseSpeed: 6.9 + fitness * 1.1 + rng.noise(0.15), temp: temp, rng: &rng, index: counter.ride))
            case 7: // Sat long ride on a national route section (short Han ride in winter)
                if skip(0.1) { continue }
                if winter || longRides.isEmpty || recoveryWeek {
                    let c = shortRides[counter.ride % shortRides.count]; counter.ride += 1
                    out.append(simulate(sport: .ride, start: at(8, 0), course: c.course, name: c.name,
                                        baseSpeed: 6.8 + fitness * 1.0 + rng.noise(0.15), temp: temp, rng: &rng, index: counter.ride))
                } else {
                    let c = longRides[counter.long % longRides.count]; counter.long += 1
                    out.append(simulate(sport: .ride, start: at(7, 0), course: c.course, name: c.name,
                                        baseSpeed: 6.4 + fitness * 1.0 + rng.noise(0.2), temp: temp, rng: &rng, index: 10_000 + counter.long))
                }
            case 1: // Sun easy long run
                if skip(0.3) { continue }
                let c = runs[counter.run % runs.count]; counter.run += 1
                out.append(simulate(sport: .run, start: at(7, 30), course: c.course, name: c.name,
                                    baseSpeed: 2.8 + fitness * 0.35 + rng.noise(0.05), temp: temp, rng: &rng, index: counter.run))
            default: continue
            }
        }
        return out
    }
}
