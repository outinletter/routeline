import Foundation

struct ReadinessResult {
    let score: Int?
    let headline: String
    let advice: String
    let reasons: [String]
}

/// Combines HRV, resting HR, sleep, form (TSB) and workload ratio into a daily recommendation.
enum Readiness {
    static func evaluate(wellness: [Wellness], tsb: Double?, acwr: Double?) -> ReadinessResult {
        var score = 70.0
        var reasons: [String] = []
        var signals = 0
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        func age(_ d: Date) -> Int { cal.dateComponents([.day], from: d, to: today).day ?? 99 }
        let recent = wellness.filter { age($0.date) <= 1 }
        let baseline = wellness.filter { age($0.date) >= 2 }

        if let hrv = recent.compactMap(\.hrv).last {
            let base = baseline.compactMap(\.hrv)
            if base.count >= 7, let m = Series.mean(base), m > 0 {
                let sd = Series.std(base)
                let z = sd > 0 ? (hrv - m) / sd : 0
                score += max(-25, min(15, z * 10)); signals += 1
                let pct = (hrv - m) / m * 100
                reasons.append(String(format: "HRV %.0f ms, %@%.0f%% vs your 60-day baseline", hrv, pct >= 0 ? "+" : "", pct))
            }
        }
        if let rhr = recent.compactMap(\.restingHR).last, let m = Series.mean(baseline.compactMap(\.restingHR)) {
            let diff = rhr - m
            signals += 1
            if diff >= 5 { score -= 12; reasons.append(String(format: "Resting HR %.0f bpm, %.0f above normal", rhr, diff)) }
            else if diff <= -2 { score += 3; reasons.append(String(format: "Resting HR %.0f bpm, below normal", rhr)) }
        }
        if let sleep = wellness.last(where: { age($0.date) == 0 })?.sleepHours {
            signals += 1
            if sleep < 6 { score -= 12 } else if sleep < 7 { score -= 5 } else if sleep >= 7.5 { score += 5 }
            reasons.append(String(format: "Slept %.1f h last night", sleep))
        }
        if let tsb {
            signals += 1
            if tsb < -30 { score -= 18; reasons.append(String(format: "Form %.0f: deep fatigue from recent training", tsb)) }
            else if tsb < -15 { score -= 8; reasons.append(String(format: "Form %.0f: productive but tired", tsb)) }
            else if tsb > 10 { score += 5; reasons.append(String(format: "Form +%.0f: fresh", tsb)) }
        }
        if let acwr {
            if acwr > 1.5 { score -= 10; reasons.append(String(format: "Last 7 days are %.1f× your 4-week average — injury risk rises", acwr)) }
            else if acwr < 0.8 { reasons.append(String(format: "Load ratio %.1f: lighter week", acwr)) }
        }

        guard signals > 0 else {
            return ReadinessResult(score: nil, headline: "Not enough data yet",
                                   advice: "Import activities and connect Apple Health for HRV, resting heart rate and sleep.",
                                   reasons: [])
        }
        let s = Int(max(0, min(100, score)).rounded())
        let (headline, advice): (String, String)
        switch s {
        case 75...: (headline, advice) = ("Ready for intensity", "A good day for intervals, a race-pace session or a hard group ride.")
        case 50..<75: (headline, advice) = ("Train steady", "Keep it aerobic: endurance pace, conversational effort.")
        default: (headline, advice) = ("Recovery day", "Rest or an easy 30–45 minutes. Hard work today adds fatigue more than fitness.")
        }
        return ReadinessResult(score: s, headline: headline, advice: advice, reasons: reasons)
    }
}
