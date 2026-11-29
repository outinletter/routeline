import SwiftUI
import SwiftData
import Charts
import MapKit

private struct ChartPoint: Identifiable {
    let id: Int
    let minute: Double
    let hr: Double?
    let power: Double?
    let pace: Double?
    let alt: Double?
    let wbal: Double?
}

struct ActivityDetailView: View {
    @Bindable var activity: Activity
    @Query(sort: \Gear.createdAt) private var gears: [Gear]
    @Query(sort: \Activity.startDate, order: .reverse) private var all: [Activity]
    @State private var points: [ChartPoint] = []
    @State private var shareImage: UIImage?
    @State private var cpUsed: (cp: Double, wPrime: Double)?
    @State private var extras = DetailExtras()
    @State private var mapMode = MapMode.route
    @State private var samples: [Sample] = []
    @State private var selection: ClosedRange<Double>?

    private var isRide: Bool { activity.sport == .ride }

    enum MapMode: String, CaseIterable, Identifiable {
        case route = "Route", speed = "Speed", heart = "Heart rate"
        var id: String { rawValue }
    }

    struct DetailExtras {
        var climbs: [Climb] = []
        var fatigue: [FatigueBlock] = []
        var onset: Int?
        var speed: [RouteSegment] = []
        var heart: [RouteSegment] = []
        var splits: [Lap] = []
        var intervals: [Lap] = []
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                statsGrid
                let insights = Insights.forActivity(activity, history: all)
                if !insights.isEmpty {
                    Card(title: "Analysis") {
                        ForEach(insights, id: \.self) { Label($0, systemImage: "circle.fill").font(.subheadline).labelStyle(BulletLabel()) }
                    }
                }
                if activity.coordinates.count > 1 { mapCard }
                chartsCard
                selectionCard
                lapsCard
                fatigueCard
                climbsCard
                zonesCard
                bestsCard
                courseCard
                gearCard
            }
            .padding()
        }
        .navigationTitle(activity.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let img = shareImage {
                ShareLink(item: Image(uiImage: img), preview: SharePreview(activity.name, image: Image(uiImage: img))) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .task(id: activity.uid) { await load() }
    }

    // MARK: Stats

    private var statsGrid: some View {
        let a = activity
        return LazyVGrid(columns: metricColumns, spacing: 8) {
            StatTile(title: "Distance", value: Fmt.km(a.distance), unit: "km")
            StatTile(title: "Moving time", value: Fmt.duration(a.movingTime))
            StatTile(title: "Climbing", value: Fmt.int(a.elevationGain), unit: "m")
            if isRide {
                StatTile(title: "Speed", value: Fmt.kmh(a.avgSpeed), unit: "km/h")
                StatTile(title: "Avg power", value: Fmt.int(a.avgPower), unit: "W")
                StatTile(title: "NP", value: Fmt.int(a.normalizedPower), unit: "W", info: .np)
            } else {
                StatTile(title: "Pace", value: Fmt.paceFromSpeed(a.avgSpeed), unit: "/km")
                StatTile(title: "GAP", value: a.gradeAdjustedSpeed.map(Fmt.paceFromSpeed) ?? "–", unit: "/km", info: .gap)
                StatTile(title: "Cadence", value: Fmt.int(a.avgCadence.map { $0 < 120 ? $0 * 2 : $0 }), unit: "spm")
            }
            StatTile(title: "Avg HR", value: Fmt.int(a.avgHR), unit: "bpm")
            StatTile(title: "Max HR", value: Fmt.int(a.maxHR), unit: "bpm")
            StatTile(title: "Load", value: Fmt.int(a.load), info: .load)
            StatTile(title: "Intensity", value: a.intensity.map { String(format: "%.2f", $0) } ?? "–", info: .intensity)
            StatTile(title: "HR drift", value: a.decoupling.map { String(format: "%.1f", $0) } ?? "–", unit: "%", info: .decoupling)
            StatTile(title: "Efficiency", value: a.efficiency.map { String(format: "%.2f", $0) } ?? "–", info: .ef)
        }
    }

    // MARK: Charts

    @ViewBuilder private var chartsCard: some View {
        if !points.isEmpty {
            Card(title: "Over time") {
                if points.contains(where: { $0.hr != nil }) {
                    Text("Heart rate (bpm)").font(.caption).foregroundStyle(.secondary)
                    Chart {
                        ForEach(points) { p in
                            if let hr = p.hr { LineMark(x: .value("Min", p.minute), y: .value("HR", hr)).foregroundStyle(.red) }
                        }
                        selectionMark
                    }
                    .chartXSelection(range: $selection)
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 120)
                }
                if isRide, points.contains(where: { $0.power != nil }) {
                    Text("Power, 30 s average (W)").font(.caption).foregroundStyle(.secondary)
                    Chart {
                        ForEach(points) { p in
                            if let w = p.power { AreaMark(x: .value("Min", p.minute), y: .value("W", w)).foregroundStyle(.orange.opacity(0.6)) }
                        }
                        selectionMark
                    }
                    .chartXSelection(range: $selection)
                    .frame(height: 120)
                }
                if !isRide, points.contains(where: { $0.pace != nil }) {
                    Text("Pace (min/km)").font(.caption).foregroundStyle(.secondary)
                    Chart {
                        ForEach(points) { p in
                            if let pace = p.pace { LineMark(x: .value("Min", p.minute), y: .value("Pace", pace / 60)).foregroundStyle(.orange) }
                        }
                        selectionMark
                    }
                    .chartXSelection(range: $selection)
                    .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                    .frame(height: 120)
                }
                if points.contains(where: { $0.alt != nil }) {
                    Text("Elevation (m)").font(.caption).foregroundStyle(.secondary)
                    Chart {
                        ForEach(points) { p in
                            if let alt = p.alt { AreaMark(x: .value("Min", p.minute), y: .value("m", alt)).foregroundStyle(.gray.opacity(0.4)) }
                        }
                        selectionMark
                    }
                    .chartXSelection(range: $selection)
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 80)
                }
                if let cp = cpUsed, points.contains(where: { $0.wbal != nil }) {
                    HStack {
                        Text(String(format: "W′ balance (kJ) · CP %.0f W, W′ %.1f kJ", cp.cp, cp.wPrime / 1000))
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                    }
                    Chart {
                        ForEach(points) { p in
                            if let w = p.wbal { LineMark(x: .value("Min", p.minute), y: .value("kJ", w / 1000)).foregroundStyle(.purple) }
                        }
                        selectionMark
                    }
                    .chartXSelection(range: $selection)
                    .frame(height: 100)
                }
            }
        }
    }

    // MARK: Map (20), fatigue (6), climbs (18)

    private var mapCard: some View {
        VStack(spacing: 8) {
            Picker("Map", selection: $mapMode) { ForEach(MapMode.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented)
            Map(initialPosition: .automatic, interactionModes: [.zoom, .pan]) {
                switch mapMode {
                case .route:
                    MapPolyline(coordinates: activity.coordinates).stroke(.orange, lineWidth: 3)
                case .speed, .heart:
                    let segs = mapMode == .speed ? extras.speed : extras.heart
                    let (lo, hi) = range(segs.map(\.value))
                    ForEach(segs) { s in
                        MapPolyline(coordinates: s.coords)
                            .stroke(segmentColor(s.value, lo, hi, highIsGood: mapMode == .speed), lineWidth: 4)
                    }
                }
                if selectedCoords.count > 1 {
                    MapPolyline(coordinates: selectedCoords).stroke(.blue, lineWidth: 6)
                }
            }
            .frame(height: 240)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            if mapMode != .route {
                let segs = mapMode == .speed ? extras.speed : extras.heart
                let (lo, hi) = range(segs.map(\.value))
                HStack {
                    Text(mapMode == .speed ? legendSpeed(lo) : "\(Int(lo)) bpm")
                    LinearGradient(colors: mapMode == .speed ? [.red, .yellow, .green] : [.green, .yellow, .red],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(height: 6).clipShape(Capsule())
                    Text(mapMode == .speed ? legendSpeed(hi) : "\(Int(hi)) bpm")
                }
                .font(.caption).foregroundStyle(.secondary)
                if segs.isEmpty { Text("No \(mapMode.rawValue.lowercased()) data on this route.").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    // MARK: Range selection and laps

    @ChartContentBuilder private var selectionMark: some ChartContent {
        if let r = selection {
            RectangleMark(xStart: .value("From", r.lowerBound), xEnd: .value("To", r.upperBound))
                .foregroundStyle(.blue.opacity(0.15))
        }
    }

    private var selectedCoords: [CLLocationCoordinate2D] {
        guard let r = selection else { return [] }
        return samples.compactMap { s in
            guard s.t / 60 >= r.lowerBound, s.t / 60 <= r.upperBound, let la = s.lat, let lo = s.lon else { return nil }
            return CLLocationCoordinate2D(latitude: la, longitude: lo)
        }
    }

    @ViewBuilder private var selectionCard: some View {
        if let r = selection, !samples.isEmpty {
            let lap = Laps.lap(samples, from: Int(r.lowerBound * 60), to: Int(r.upperBound * 60))
            Card(title: "Selected range", subtitle: "\(Fmt.duration(r.lowerBound * 60)) – \(Fmt.duration(r.upperBound * 60))") {
                LazyVGrid(columns: metricColumns, spacing: 8) { lapTiles(lap) }
                Button("Clear selection") { selection = nil }.font(.subheadline)
            }
        } else if !points.isEmpty {
            Text("Drag across a chart to analyse a range and see it on the map.")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func lapTiles(_ l: Lap) -> some View {
        StatTile(title: "Time", value: Fmt.duration(Double(l.duration)))
        StatTile(title: "Distance", value: Fmt.km(l.distance), unit: "km")
        if isRide {
            StatTile(title: "Speed", value: Fmt.kmh(l.speed ?? 0), unit: "km/h")
            StatTile(title: "Avg power", value: Fmt.int(l.avgPower), unit: "W")
            StatTile(title: "NP", value: Fmt.int(l.np), unit: "W")
            StatTile(title: "% FTP", value: Fmt.int((l.np ?? l.avgPower).map { $0 / max(Profile.current.ftp, 1) * 100 }), unit: "%")
        } else {
            StatTile(title: "Pace", value: l.speed.map(Fmt.paceFromSpeed) ?? "–", unit: "/km")
        }
        StatTile(title: "Avg HR", value: Fmt.int(l.avgHR), unit: "bpm")
    }

    @ViewBuilder private var lapsCard: some View {
        if !extras.intervals.isEmpty {
            lapTable("Hard efforts", subtitle: isRide ? "Above 105% FTP for 30 s or more" : "Faster than threshold pace for 30 s or more", extras.intervals)
        }
        if extras.splits.count > 1 { lapTable("Splits", subtitle: isRide ? "Every 5 km" : "Every 1 km", extras.splits) }
    }

    private func lapTable(_ title: String, subtitle: String, _ laps: [Lap]) -> some View {
        Card(title: title, subtitle: subtitle) {
            Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 6) {
                GridRow {
                    Text("#").gridColumnAlignment(.leading)
                    Text("Time"); Text("km")
                    Text(isRide ? "W" : "/km"); Text("bpm")
                }
                .font(.caption).foregroundStyle(.secondary)
                ForEach(laps) { l in lapRow(l) }
            }
            Text("Tap a row to show it on the charts and map.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func lapRow(_ l: Lap) -> some View {
        GridRow {
            Text("\(l.id + 1)").gridColumnAlignment(.leading)
            Text(Fmt.duration(Double(l.duration)))
            Text(Fmt.km(l.distance))
            Text(isRide ? Fmt.int(l.np ?? l.avgPower) : (l.speed.map(Fmt.paceFromSpeed) ?? "–"))
            Text(Fmt.int(l.avgHR))
        }
        .font(.subheadline.monospacedDigit())
        .contentShape(Rectangle())
        .onTapGesture { selection = Double(l.start) / 60 ... Double(l.start + l.duration) / 60 }
    }

    private func legendSpeed(_ v: Double) -> String { isRide ? "\(Fmt.kmh(v)) km/h" : "\(Fmt.paceFromSpeed(v))/km" }

    /// 10th–90th percentile so a few outliers don't wash out the colors.
    private func range(_ v: [Double]) -> (Double, Double) {
        let s = v.sorted()
        guard s.count > 2 else { return (s.first ?? 0, s.last ?? 1) }
        return (s[s.count / 10], s[s.count * 9 / 10])
    }

    private func segmentColor(_ v: Double, _ lo: Double, _ hi: Double, highIsGood: Bool) -> Color {
        var f = hi > lo ? (v - lo) / (hi - lo) : 0.5
        f = min(max(f, 0), 1)
        if !highIsGood { f = 1 - f }
        return Color(hue: 0.33 * f, saturation: 0.9, brightness: 0.95)
    }

    @ViewBuilder private var fatigueCard: some View {
        if !extras.fatigue.isEmpty {
            Card(title: "When fatigue set in", info: .decoupling) {
                Chart {
                    RuleMark(y: .value("Start", 100)).foregroundStyle(.secondary).lineStyle(StrokeStyle(dash: [4]))
                    ForEach(extras.fatigue) { b in
                        LineMark(x: .value("Min", b.minute), y: .value("%", b.percent)).foregroundStyle(.purple)
                        PointMark(x: .value("Min", b.minute), y: .value("%", b.percent)).foregroundStyle(.purple)
                    }
                    if let o = extras.onset {
                        RuleMark(x: .value("Onset", o)).foregroundStyle(.red)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxisLabel("Minutes")
                .frame(height: 150)
                Text(extras.onset.map { "\(isRide ? "Power" : "Pace") per heartbeat dropped below 95% of your early-ride level from minute \($0). That's roughly how long you can hold this effort before fueling or pacing needs to change." }
                     ?? "Output per heartbeat stayed within 5% of the start the whole way — no fatigue signature.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var climbsCard: some View {
        if !extras.climbs.isEmpty {
            Card(title: "Climbs", subtitle: "\(extras.climbs.count) detected") {
                ForEach(extras.climbs) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        LabeledContent {
                            Text(Fmt.duration(c.duration)).monospacedDigit()
                        } label: {
                            Text(String(format: "%.1f km at %.1f%%", c.length / 1000, c.grade))
                            Text(String(format: "from km %.1f · +%.0f m · VAM %.0f m/h", c.startKm, c.gain, c.vam))
                        }
                        .font(.subheadline)
                    }
                }
                Text("VAM (vertical meters per hour) lets you compare climbing ability across different hills. 1,000+ is strong for amateurs.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Zones, bests, course, gear

    @ViewBuilder private var zonesCard: some View {
        let total = activity.zoneTimes.reduce(0, +)
        if total > 0 {
            Card(title: "Intensity distribution (\(activity.zoneBasis))", info: .polarized) {
                ForEach(Array(zip(["Easy", "Moderate", "Hard"], activity.zoneTimes)), id: \.0) { name, secs in
                    ProgressView(value: secs / total) {
                        HStack {
                            Text(name)
                            Spacer()
                            Text("\(Int((secs / total * 100).rounded()))% · \(Fmt.duration(secs))").monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                    }
                    .tint(name == "Easy" ? .green : name == "Moderate" ? .yellow : .red)
                }
            }
        }
    }

    @ViewBuilder private var bestsCard: some View {
        if isRide, !activity.powerCurve.isEmpty {
            Card(title: "Best power") {
                LazyVGrid(columns: metricColumns, spacing: 8) {
                    ForEach([5, 60, 300, 1200, 3600], id: \.self) { secs in
                        if let i = PowerAnalysis.index(of: secs), activity.powerCurve[i] > 0 {
                            StatTile(title: PowerAnalysis.label(secs), value: Fmt.int(activity.powerCurve[i]), unit: "W")
                        }
                    }
                }
            }
        } else if !isRide, activity.runBests.contains(where: { $0 > 0 }) {
            Card(title: "Best efforts") {
                ForEach(Array(RunAnalysis.bestLabels.enumerated()), id: \.offset) { i, label in
                    if i < activity.runBests.count, activity.runBests[i] > 0 {
                        LabeledContent(label, value: Fmt.duration(activity.runBests[i])).font(.subheadline)
                    }
                }
            }
        }
    }

    @ViewBuilder private var courseCard: some View {
        if let cid = activity.courseID {
            let members = all.filter { $0.courseID == cid }.sorted { $0.movingTime < $1.movingTime }
            if members.count > 1 {
                Card(title: "Same course", subtitle: "\(members.count) efforts") {
                    Text(courseSummary(members)).font(.subheadline)
                    ForEach(members.prefix(5)) { m in courseRow(m) }
                    NavigationLink("Course history") { CourseHistoryView(courseID: cid) }.font(.subheadline)
                }
            }
        }
    }

    private func courseSummary(_ members: [Activity]) -> String {
        let rank = (members.firstIndex { $0.uid == activity.uid } ?? 0) + 1
        let avg = members.reduce(0.0) { $0 + $1.movingTime } / Double(members.count)
        let cmp = activity.movingTime <= avg ? "Faster" : "Slower"
        return "Rank #\(rank) of \(members.count). \(cmp) than your average (\(Fmt.duration(avg)))."
    }

    private func courseRow(_ m: Activity) -> some View {
        LabeledContent {
            Text(Fmt.duration(m.movingTime)).monospacedDigit()
        } label: {
            Text(m.startDate, format: .dateTime.year().month().day())
            if let hr = m.avgHR { Text("\(Int(hr)) bpm") }
        }
        .font(.footnote)
        .fontWeight(m.uid == activity.uid ? .bold : .regular)
    }

    private var gearCard: some View {
        Card(title: "Gear") {
            Picker("Used", selection: $activity.gear) {
                Text("None").tag(Gear?.none)
                ForEach(gears.filter { $0.sport == activity.sport && !$0.retired }) { Text($0.name).tag(Gear?.some($0)) }
            }
        }
    }

    // MARK: Loading

    private func load() async {
        let data = activity.samplesData
        let ride = isRide
        let profile = Profile.current
        let curve = activity.powerCurve
        let result = await Task.detached(priority: .userInitiated) {
            Self.buildSeries(data: data, ride: ride, profile: profile, curve: curve)
        }.value
        points = result.0
        if let data, let decoded = try? JSONDecoder().decode([Sample].self, from: data) { samples = decoded }
        cpUsed = result.1
        renderShareImage()
        let profile2 = profile
        extras = await Task.detached(priority: .utility) {
            Self.buildExtras(data: data, ride: ride, profile: profile2)
        }.value
    }

    private nonisolated static func buildExtras(data: Data?, ride: Bool, profile: Profile) -> DetailExtras {
        guard let data, let s = try? JSONDecoder().decode([Sample].self, from: data) else { return DetailExtras() }
        var e = DetailExtras()
        e.climbs = Analytics.climbs(s)
        e.splits = Laps.splits(s, ride: ride)
        e.intervals = Laps.intervals(s, ride: ride, profile: profile)
        e.speed = Analytics.segments(s, metric: Analytics.speedOf)
        e.heart = Analytics.segments(s, metric: Analytics.hrOf)
        let hr = Series.perSecond(s) { $0.hr }
        var output: [Double] = []
        if ride {
            output = Series.perSecond(s) { $0.power }
        } else {
            let dist = Series.perSecond(s) { $0.dist }
            if dist.count > 1 {
                var raw: [Double] = [0]
                for i in 1..<dist.count { raw.append(Swift.max(0, dist[i] - dist[i - 1])) }
                output = RunAnalysis.gradeAdjusted(speed: Series.rolling(raw, window: 5), altitude: Series.perSecond(s) { $0.alt })
            }
        }
        if output.contains(where: { $0 > 0 }) {
            let f = Analytics.fatigueCurve(output: output, hr: hr)
            e.fatigue = f.blocks
            e.onset = f.onset
        }
        return e
    }

    private nonisolated static func buildSeries(data: Data?, ride: Bool, profile: Profile, curve: [Double])
        -> ([ChartPoint], (cp: Double, wPrime: Double)?) {
            guard let data, let samples = try? JSONDecoder().decode([Sample].self, from: data) else { return ([], nil) }
            let hr = Series.perSecond(samples) { $0.hr }
            var pw: [Double] = []
            if ride { pw = Series.perSecond(samples) { $0.power } }
            let dist = Series.perSecond(samples) { $0.dist }
            let alt = Series.perSecond(samples) { $0.alt }
            let n = max(max(hr.count, pw.count), max(dist.count, alt.count))
            guard n > 60 else { return ([], nil) }
            let pw30 = Series.rolling(pw, window: 30)
            var speed: [Double] = []
            if dist.count > 1 {
                var raw: [Double] = [0]
                for i in 1..<dist.count { raw.append(Swift.max(0, dist[i] - dist[i - 1])) }
                speed = Series.rolling(raw, window: 15)
            }
            var cp: (cp: Double, wPrime: Double)?
            var wbal: [Double] = []
            if ride, pw.contains(where: { $0 > 0 }) {
                cp = PowerAnalysis.criticalPower(curve) ?? (profile.ftp, 20000)
                wbal = PowerAnalysis.wPrimeBalance(pw, cp: cp!.cp, wPrime: cp!.wPrime)
            }
            let step = Series.downsampleStep(n, to: 500)
            let pts: [ChartPoint] = stride(from: 0, to: n, by: step).map { (i: Int) -> ChartPoint in
                ChartPoint(id: i, minute: Double(i) / 60,
                           hr: value(hr, i, min: 30),
                           power: value(pw30, i, min: -1),
                           pace: value(speed, i, min: 1.0).map { Swift.min(1000 / $0, 900) },
                           alt: value(alt, i, min: -10_000),
                           wbal: value(wbal, i, min: -1_000_000))
            }
            return (pts, cp)
    }

    private nonisolated static func value(_ a: [Double], _ i: Int, min: Double) -> Double? {
        i < a.count && a[i] > min ? a[i] : nil
    }

    private func renderShareImage() {
        let card = ShareCardView(snapshot: .init(activity: activity))
        let r = ImageRenderer(content: card)
        r.scale = 3
        shareImage = r.uiImage
    }
}
