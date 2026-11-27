import SwiftUI
import SwiftData
import Charts

// MARK: - F. Race prep (21, 22, 23)

struct RaceView: View {
    @Query(sort: \Activity.startDate, order: .reverse) private var activities: [Activity]
    @AppStorage("race.date") private var raceDateValue = Date.now.addingTimeInterval(42 * 86400).timeIntervalSince1970
    @AppStorage("race.sport") private var sportRaw = Sport.run.rawValue
    @AppStorage("race.distance") private var distance = 10000.0
    @AppStorage("race.target") private var target = 3000.0
    @AppStorage("race.targetFTP") private var targetFTP = 250.0
    @AppStorage("race.courseUID") private var courseUID = ""
    @AppStorage(ProfileKey.ftp) private var ftp = 200.0
    @AppStorage(ProfileKey.weight) private var weight = 70.0
    @State private var splits: [Split] = []

    private var sport: Sport { Sport(rawValue: sportRaw) ?? .run }
    private var raceDate: Binding<Date> {
        Binding(get: { Date(timeIntervalSince1970: raceDateValue) }, set: { raceDateValue = $0.timeIntervalSince1970 })
    }
    private var daysToRace: Int {
        max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now),
                                               to: Calendar.current.startOfDay(for: raceDate.wrappedValue)).day ?? 0)
    }

    var body: some View {
        Form {
            Section("Your race") {
                DatePicker("Date", selection: raceDate, in: Date.now..., displayedComponents: .date)
                Picker("Sport", selection: $sportRaw) { ForEach(Sport.allCases) { Text($0.label).tag($0.rawValue) } }
                NumberField(title: "Distance", value: Binding(get: { distance / 1000 }, set: { distance = $0 * 1000 }), unit: "km")
                LabeledContent("Target time") { TimeField(seconds: $target) }
                Picker("Course (optional)", selection: $courseUID) {
                    Text("None").tag("")
                    ForEach(activities.filter { $0.sport == sport && $0.routeData != nil }.prefix(50)) { a in
                        Text("\(a.name) · \(Fmt.km(a.distance)) km").tag(a.uid)
                    }
                }
            }
            Section { projectionView } header: { Text("Form on race day · \(daysToRace) days to go") }
            Section { gapView } header: { Text("Gap to target") }
            if !courseUID.isEmpty {
                Section { pacingView } header: { Text("Even-effort pacing plan") } footer: {
                    Text("Splits are slower on climbs and faster on descents so effort stays even. Built from the elevation of the course you picked.")
                }
            }
        }
        .navigationTitle("Race prep")
        .task(id: "\(courseUID)-\(target)-\(sportRaw)") { await buildSplits() }
    }

    // 21. Taper projection
    @ViewBuilder private var projectionView: some View {
        let loads = activities.map { ($0.startDate, $0.load) }
        let pmc = LoadModel.pmc(loads)
        let recent = activities.filter { $0.startDate > Date.now.addingTimeInterval(-28 * 86400) }.reduce(0) { $0 + $1.load } / 28
        let keep = Analytics.project(from: pmc.last, days: daysToRace, daily: recent, taperDays: 0, taperFactor: 1)
        let taper = Analytics.project(from: pmc.last, days: daysToRace, daily: recent, taperDays: min(10, daysToRace), taperFactor: 0.5)
        if daysToRace < 1 || pmc.isEmpty {
            Text("Set a future race date and import some training first.").font(.footnote).foregroundStyle(.secondary)
        } else {
            Chart {
                ForEach(keep) { d in
                    LineMark(x: .value("Day", d.date), y: .value("Form", d.tsb)).foregroundStyle(by: .value("Plan", "Keep training"))
                }
                ForEach(taper) { d in
                    LineMark(x: .value("Day", d.date), y: .value("Form", d.tsb)).foregroundStyle(by: .value("Plan", "10-day taper"))
                }
                RuleMark(y: .value("Race-ready", 5)).foregroundStyle(.secondary).lineStyle(StrokeStyle(dash: [4]))
            }
            .chartForegroundStyleScale(["Keep training": Color.gray, "10-day taper": Color.green])
            .frame(height: 170)
            let k = keep.last?.tsb ?? 0, t = taper.last?.tsb ?? 0
            Text(String(format: "Keep your current load (%.0f/day): form %.0f on race day. Taper the last 10 days to half: form %.0f, fitness %.0f.",
                        recent, k, t, taper.last?.ctl ?? 0))
                .font(.footnote)
            Text(t >= 5 && t <= 25 ? "The taper lands you in the race-ready zone (+5 to +25)." :
                    t < 5 ? "Even with a taper you'll still be tired. Cut more volume or taper longer." :
                    "You'll be very fresh; a shorter taper keeps more fitness.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    // 22. Gap to target
    @ViewBuilder private var gapView: some View {
        if sport == .run {
            let needed = RunAnalysis.vdot(distance: distance, time: target)
            let since = Date.now.addingTimeInterval(-90 * 86400)
            let current = activities.filter { $0.sport == .run && $0.startDate >= since }
                .flatMap { a in a.runBests.enumerated().compactMap { i, t in i >= 1 && t > 0 ? RunAnalysis.vdot(distance: RunAnalysis.bestDistances[i], time: t) : nil } }
                .max()
            LabeledContent("Needed VDOT", value: needed.map { String(format: "%.1f", $0) } ?? "–")
            LabeledContent("Your VDOT (90 days)", value: current.map { String(format: "%.1f", $0) } ?? "–")
            if let n = needed, let c = current {
                LabeledContent("Predicted time now", value: Fmt.duration(RunAnalysis.predictTime(distance: distance, vdot: c)))
                Text(c >= n ? "You're already capable of the target. Pace it evenly."
                     : String(format: "You need about %.1f more VDOT points (roughly %.0f%% more fitness). Typical gain: 1 point per 4–6 weeks of consistent training.",
                              n - c, (n - c) / c * 100))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } else {
            NumberField(title: "Target FTP", value: $targetFTP, unit: "W")
            LabeledContent("Current FTP", value: "\(Int(ftp)) W · \(String(format: "%.2f", ftp / max(weight, 30))) W/kg")
            LabeledContent("Target", value: String(format: "%.2f W/kg", targetFTP / max(weight, 30)))
            Text(ftp >= targetFTP ? "Target reached." :
                    String(format: "%.0f W to go (%.0f%%). Structured training typically adds 1–2%% FTP per month.",
                           targetFTP - ftp, (targetFTP - ftp) / ftp * 100))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    // 23. Pacing plan
    @ViewBuilder private var pacingView: some View {
        if splits.isEmpty {
            Text("This course has no elevation data.").font(.footnote).foregroundStyle(.secondary)
        } else {
            ForEach(splits) { s in
                LabeledContent {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(sport == .run ? "\(Fmt.pace(s.time / (s.length / 1000)))/km" : "\(Fmt.kmh(s.length / s.time)) km/h")
                            .monospacedDigit()
                        Text(Fmt.duration(s.time)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                } label: {
                    Text(String(format: "%.0f–%.0f km", s.startKm, s.startKm + s.length / 1000))
                    Text(String(format: "%+.1f%% grade", s.grade))
                }
                .font(.subheadline)
            }
        }
    }

    private func buildSplits() async {
        guard let a = activities.first(where: { $0.uid == courseUID }), let data = a.samplesData else { splits = []; return }
        let sport = sport, target = target
        let scale = distance / max(a.distance, 1)
        splits = await Task.detached {
            guard let s = try? JSONDecoder().decode([Sample].self, from: data) else { return [] }
            // Stretch the course to the race distance if they differ slightly.
            let scaled = s.map { x -> Sample in var y = x; y.dist = (x.dist ?? 0) * scale; return y }
            return Analytics.pacingPlan(scaled, sport: sport, target: target)
        }.value
    }
}

/// h:mm:ss entry.
struct TimeField: View {
    @Binding var seconds: Double
    @State private var text = ""

    var body: some View {
        TextField("h:mm:ss", text: $text)
            .keyboardType(.numbersAndPunctuation)
            .multilineTextAlignment(.trailing)
            .frame(minWidth: 72, maxWidth: 110)
            .onAppear { text = Fmt.duration(seconds) }
            .onSubmit {
                let parts = text.split(separator: ":").compactMap { Double($0) }
                let v = parts.reduce(0) { $0 * 60 + $1 }
                if v > 0 { seconds = v }
                text = Fmt.duration(seconds)
            }
    }
}
