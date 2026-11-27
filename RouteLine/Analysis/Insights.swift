import Foundation

/// Plain-language explanations of each metric.
enum MetricInfo: String, Identifiable {
    case readiness, ctl, atl, tsb, acwr, load, intensity, np, decoupling, ef, ftp, cp, wPrime, vdot, gap, polarized

    var id: String { rawValue }

    var title: String {
        switch self {
        case .readiness: "Readiness"
        case .ctl: "Fitness (CTL)"
        case .atl: "Fatigue (ATL)"
        case .tsb: "Form (TSB)"
        case .acwr: "Load ratio (ACWR)"
        case .load: "Training load"
        case .intensity: "Intensity factor"
        case .np: "Normalized Power"
        case .decoupling: "Heart-rate drift"
        case .ef: "Efficiency factor"
        case .ftp: "FTP"
        case .cp: "Critical Power"
        case .wPrime: "W′ (anaerobic reserve)"
        case .vdot: "VDOT"
        case .gap: "Grade-adjusted pace"
        case .polarized: "Intensity distribution"
        }
    }

    var summary: String {
        switch self {
        case .readiness: "A 0–100 estimate of how ready you are to train hard today, combining HRV, resting heart rate, sleep, form and recent load changes."
        case .ctl: "Your 6-week average daily training load. It rises slowly when you train consistently — it is the best single number for fitness."
        case .atl: "Your 1-week average daily load. It reacts quickly and shows how tired recent training has made you."
        case .tsb: "Fitness minus fatigue. Negative means you are carrying fatigue; positive means you are fresh."
        case .acwr: "Load of the last 7 days divided by your weekly average over 28 days. Sudden jumps raise injury risk."
        case .load: "How much stress an activity put on your body, scaled so one hour at threshold = 100. Calculated from power, pace or heart rate."
        case .intensity: "How hard the activity was relative to your threshold. 1.0 means a full hour-long race effort."
        case .np: "The power you could have held at a steady effort for the same physiological cost. It accounts for surges and coasting."
        case .decoupling: "How much your heart rate rose relative to power or pace from the first to the second half of a steady workout."
        case .ef: "Output per heartbeat (NP ÷ HR for rides, grade-adjusted speed ÷ HR for runs). Rising over months = improving aerobic fitness."
        case .ftp: "Functional Threshold Power: the highest power you can sustain for about an hour. All power zones and loads depend on it."
        case .cp: "The power you can hold for a long time without draining your anaerobic reserve. Estimated from your 3–20 minute bests."
        case .wPrime: "The finite amount of work (kJ) you can do above Critical Power — your sprint and attack budget."
        case .vdot: "Jack Daniels' running fitness score, derived from your best recent performances. Higher is faster."
        case .gap: "Your pace converted to a flat-road equivalent effort, so hilly runs can be compared with flat ones."
        case .polarized: "Share of time spent easy, moderate and hard. Most endurance athletes improve with ~80% easy and the rest truly hard."
        }
    }

    var howToRead: String {
        switch self {
        case .readiness: "75+: go hard. 50–74: steady aerobic work. Below 50: recover."
        case .ctl: "Beginners 20–40, trained amateurs 50–80, elite 100+. Raise it by no more than 5–8 points per week."
        case .atl: "Compare it with fitness: fatigue far above fitness means you need recovery soon."
        case .tsb: "Below −30: overreaching risk. −10 to −30: productive training. +5 to +25: race-ready."
        case .acwr: "0.8–1.3 is the sweet spot. Above 1.5, injury risk climbs."
        case .load: "Under 50: easy, recovered by tomorrow. 50–150: moderate. 150–300: hard, 2–3 days. 300+: very hard."
        case .intensity: "Below 0.75 endurance, 0.75–0.85 tempo, 0.85–0.95 sweet spot, 0.95–1.05 threshold, above 1.05 race or intervals."
        case .np: "Compare NP with average power: a big gap means a surgy ride."
        case .decoupling: "Under 5% on long steady sessions means your aerobic base is solid. Over 5% suggests endurance, fueling or heat limits."
        case .ef: "Only compare similar steady sessions. Watch the trend, not single values."
        case .ftp: "RouteLine estimates it from your recent power curve. Update it when the estimate changes by 3% or more."
        case .cp: "Usually a little above FTP. Use it for pacing time trials and long climbs."
        case .wPrime: "Typical values 10–25 kJ. In the W′ balance chart, hitting zero means you can't hold above-CP efforts any longer."
        case .vdot: "Use the training paces it gives you instead of guessing."
        case .gap: "If GAP is much faster than actual pace, the course was hilly and your effort was higher than the pace suggests."
        case .polarized: "Too much moderate 'grey zone' time is the most common amateur mistake: make easy days easier and hard days harder."
        }
    }
}

enum Insights {
    /// Automatic post-activity report: effort level, recovery, durability and new bests.
    static func forActivity(_ a: Activity, history: [Activity]) -> [String] {
        var out: [String] = []
        if let f = a.intensity {
            let zone: String
            switch f {
            case ..<0.65: zone = "recovery"
            case ..<0.80: zone = "endurance"
            case ..<0.90: zone = "tempo"
            case ..<1.0: zone = "sweet-spot / threshold"
            default: zone = "above-threshold, race-level"
            }
            out.append(String(format: "Intensity %.2f — a %@ effort.", f, zone))
        }
        let l = a.load
        let recovery = l < 50 ? "you should be recovered by tomorrow"
            : l < 150 ? "expect some fatigue tomorrow, recovered in 1–2 days"
            : l < 300 ? "fatigue likely for 2–3 days"
            : "very hard — plan several easy days"
        out.append("Load \(Int(l.rounded())) (\(a.loadMethod)): \(recovery).")

        if let d = a.decoupling {
            out.append(d <= 5
                ? String(format: "Heart-rate drift %.1f%% — aerobic durability looks solid.", d)
                : String(format: "Heart-rate drift %.1f%% (over 5%%) — the second half cost more. Endurance base, fueling or heat may be limiting.", d))
        }

        let before = history.filter { $0.sportRaw == a.sportRaw && $0.startDate < a.startDate }
        if !before.isEmpty {
            if a.sport == .ride, !a.powerCurve.isEmpty {
                for (secs, label) in [(5, "5-second"), (60, "1-minute"), (300, "5-minute"), (1200, "20-minute"), (3600, "60-minute")] {
                    guard let i = PowerAnalysis.index(of: secs), i < a.powerCurve.count, a.powerCurve[i] > 0 else { continue }
                    let prev = before.compactMap { $0.powerCurve.count > i ? $0.powerCurve[i] : nil }.max() ?? 0
                    if a.powerCurve[i] > prev {
                        out.append("New best \(label) power: \(Int(a.powerCurve[i])) W" + (prev > 0 ? " (+\(Int(a.powerCurve[i] - prev)) W)." : "."))
                    }
                }
            }
            if a.sport == .run {
                for (i, label) in RunAnalysis.bestLabels.enumerated() where i < a.runBests.count && a.runBests[i] > 0 {
                    let prev = before.compactMap { $0.runBests.count > i && $0.runBests[i] > 0 ? $0.runBests[i] : nil }.min()
                    if prev == nil || a.runBests[i] < prev! { out.append("New best \(label): \(Fmt.duration(a.runBests[i])).") }
                }
            }
        }
        if a.sport == .run, let g = a.gradeAdjustedSpeed, a.elevationGain > 50, a.avgSpeed > 0 {
            out.append("Grade-adjusted pace \(Fmt.paceFromSpeed(g))/km vs actual \(Fmt.paceFromSpeed(a.avgSpeed))/km over \(Int(a.elevationGain)) m of climbing.")
        }
        return out
    }
}
