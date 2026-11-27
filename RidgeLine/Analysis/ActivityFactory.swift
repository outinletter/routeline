import Foundation

/// Turns raw samples into an analyzed activity.
enum ActivityFactory {
    static func defaultName(_ sport: Sport, _ date: Date) -> String {
        let h = Calendar.current.component(.hour, from: date)
        let part = h < 5 ? "Night" : h < 12 ? "Morning" : h < 17 ? "Afternoon" : h < 21 ? "Evening" : "Night"
        return "\(part) \(sport.label)"
    }

    static func draft(from p: ParsedActivity, profile: Profile) -> ActivityDraft? {
        var s = p.samples.sorted { $0.t < $1.t }
        guard s.count >= 2 else { return nil }
        let t0 = s[0].t
        for i in s.indices { s[i].t -= t0 }
        let start = p.startDate.addingTimeInterval(t0)

        // Cumulative distance.
        if s.contains(where: { $0.dist != nil }) {
            var held = 0.0
            for i in s.indices {
                if let d = s[i].dist { held = max(held, d) }
                s[i].dist = held
            }
        } else {
            var acc = 0.0
            for i in s.indices {
                if i > 0, let a1 = s[i - 1].lat, let o1 = s[i - 1].lon, let a2 = s[i].lat, let o2 = s[i].lon {
                    acc += Series.haversine(a1, o1, a2, o2)
                }
                s[i].dist = acc
            }
        }

        let elapsed = s[s.count - 1].t
        guard elapsed >= 60 else { return nil }
        let distance = s[s.count - 1].dist ?? 0

        // Moving time: skip pauses and stops.
        let minSpeed = p.sport == .ride ? 1.0 : 0.6
        var moving = 0.0
        for i in 1..<s.count {
            let dt = s[i].t - s[i - 1].t
            guard dt > 0, dt <= 15 else { continue }
            let v = s[i].speed ?? (((s[i].dist ?? 0) - (s[i - 1].dist ?? 0)) / dt)
            if distance <= 0 || v >= minSpeed { moving += dt }
        }
        if moving < elapsed * 0.2 { moving = elapsed }

        let gain = elevationGain(s.compactMap(\.alt))
        let hrVals = s.compactMap(\.hr).filter { $0 > 30 && $0 < 240 }
        let avgHR = Series.mean(hrVals)
        let cadence = s.compactMap(\.cadence).filter { $0 > 0 }

        let power1s = Series.perSecond(s) { $0.power }
        let hasPower = power1s.contains { $0 > 0 }
        let pw = hasPower ? power1s : []
        let np = hasPower ? PowerAnalysis.normalizedPower(pw) : nil
        let hr1s = Series.perSecond(s) { $0.hr }
        let dist1s = Series.perSecond(s) { $0.dist }
        let alt1s = Series.perSecond(s) { $0.alt }

        var speed1s: [Double] = []
        if dist1s.count > 1 {
            speed1s = [0] + zip(dist1s.dropFirst(), dist1s).map { max(0, $0 - $1) }
            speed1s = Series.rolling(speed1s, window: 5)
        }

        var gapSpeed: Double?
        var gap1s: [Double] = []
        if p.sport == .run, speed1s.count > 30 {
            gap1s = RunAnalysis.gradeAdjusted(speed: speed1s, altitude: alt1s.count == speed1s.count ? alt1s : [])
            gapSpeed = Series.mean(gap1s.filter { $0 > minSpeed })
        }

        // Training load (TSS family).
        let hours = moving / 3600
        var load = hours * 40, method = "Time estimate"
        var intensity: Double?
        if p.sport == .ride, let np, profile.ftp > 0 {
            let f = np / profile.ftp
            intensity = f; load = hours * f * f * 100; method = "TSS · power"
        } else if p.sport == .run, let g = gapSpeed, distance > 500 {
            let f = min(g / profile.thresholdSpeed, 1.5)
            intensity = f; load = hours * f * f * 100; method = "rTSS · pace"
        } else if let ah = avgHR, profile.lthr > profile.restHR {
            let f = max(0, min((ah - profile.restHR) / (profile.lthr - profile.restHR), 1.5))
            intensity = f; load = hours * f * f * 100; method = "hrTSS · heart rate"
        }

        // Three-zone intensity distribution (low < VT1, moderate, high > threshold).
        var zones = [0.0, 0.0, 0.0], basis = "none"
        if p.sport == .ride && hasPower && profile.ftp > 0 {
            basis = "power"
            for v in pw where v > 0 { let r = v / profile.ftp; zones[r < 0.76 ? 0 : r < 1.0 ? 1 : 2] += 1 }
        } else if !hrVals.isEmpty {
            basis = "heart rate"
            for v in hr1s where v > 30 { let r = v / profile.lthr; zones[r < 0.88 ? 0 : r < 1.0 ? 1 : 2] += 1 }
        }

        var decoupling: Double?
        var efficiency: Double?
        if moving >= 1200, !hr1s.isEmpty {
            let output = p.sport == .ride ? pw : gap1s
            if output.count == hr1s.count { decoupling = PowerAnalysis.decoupling(output: output, hr: hr1s) }
        }
        if let ah = avgHR, ah > 0 {
            if let np { efficiency = np / ah } else if let g = gapSpeed { efficiency = g * 60 / ah }
        }

        // Output at a fixed aerobic heart rate (80–88% LTHR): rising over months = better base.
        var aerobic: Double?
        let aerobicSource = p.sport == .ride ? pw : gap1s
        if aerobicSource.count == hr1s.count, profile.lthr > 0 {
            var sum = 0.0, n = 0
            for k in 0..<aerobicSource.count where aerobicSource[k] > 0 {
                let r = hr1s[k] / profile.lthr
                if r >= 0.80 && r < 0.88 { sum += aerobicSource[k]; n += 1 }
            }
            if n >= 300 { aerobic = sum / Double(n) }
        }
        let avgTemp = p.temperature ?? Series.mean(s.compactMap(\.temp))

        let curve = hasPower ? PowerAnalysis.meanMax(pw) : []
        let bests = p.sport == .run && distance >= 400 ? RunAnalysis.bestEfforts(dist1s) : []

        let coords = s.compactMap { x -> [Double]? in
            guard let a = x.lat, let o = x.lon, a != 0 || o != 0 else { return nil }
            return [a, o]
        }
        let step = max(1, coords.count / 400)
        var route = stride(from: 0, to: coords.count, by: step).map { coords[$0] }
        if let l = coords.last, route.last != l { route.append(l) }

        return ActivityDraft(
            uid: p.externalID, sport: p.sport, name: p.name, startDate: start,
            elapsed: elapsed, movingTime: moving, distance: distance, elevationGain: gain,
            avgHR: avgHR, maxHR: hrVals.max(),
            avgPower: hasPower ? Series.mean(pw) : nil, normalizedPower: np,
            avgCadence: Series.mean(cadence), gradeAdjustedSpeed: gapSpeed,
            load: load, loadMethod: method, intensity: intensity,
            decoupling: decoupling, efficiency: efficiency,
            aerobicOutput: aerobic, avgTemp: avgTemp,
            powerCurve: curve, runBests: bests, zoneTimes: zones, zoneBasis: basis,
            source: p.source,
            samplesData: try? JSONEncoder().encode(s),
            routeData: route.isEmpty ? nil : try? JSONEncoder().encode(route))
    }

    /// Climbing with 2 m hysteresis on smoothed altitude to ignore GPS noise.
    static func elevationGain(_ alts: [Double]) -> Double {
        guard alts.count > 1 else { return 0 }
        let sm = Series.rolling(alts, window: 5)
        var gain = 0.0, base = sm[0]
        for a in sm {
            if a < base { base = a } else if a - base >= 2 { gain += a - base; base = a }
        }
        return gain
    }
}
