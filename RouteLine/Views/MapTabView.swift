import SwiftUI
import SwiftData
import MapKit

struct RouteLine {
    let id: String
    let coords: [CLLocationCoordinate2D]
}

final class RoutePolyline: MKPolyline {
    var uid = ""
}

/// Personal heatmap: every route drawn translucent, so frequent roads glow brighter.
struct HeatmapMapView: UIViewRepresentable {
    let routes: [RouteLine]
    let routesKey: String
    let highlight: Set<String>
    var onSelect: (String?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.overrideUserInterfaceStyle = .dark
        map.preferredConfiguration = MKStandardMapConfiguration(emphasisStyle: .muted)
        map.pointOfInterestFilter = .excludingAll
        map.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:))))
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let c = context.coordinator
        c.parent = self
        // Key on the routes actually passed in: the route list arrives after the filter key changes.
        var h = Hasher()
        routes.forEach { h.combine($0.id) }
        let key = "\(routesKey)-\(routes.count)-\(h.finalize())"
        if c.loadedKey != key {
            c.loadedKey = key
            c.highlight = highlight
            map.removeOverlays(map.overlays)
            var rect = MKMapRect.null
            for r in routes where r.coords.count > 1 {
                let p = RoutePolyline(coordinates: r.coords, count: r.coords.count)
                p.uid = r.id
                map.addOverlay(p, level: .aboveRoads)
                rect = rect.union(p.boundingMapRect)
            }
            if !rect.isNull {
                map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 40, left: 30, bottom: 40, right: 30), animated: false)
            }
            return
        }
        if c.highlight != highlight {
            c.highlight = highlight
            for case let p as RoutePolyline in map.overlays {
                if let r = map.renderer(for: p) as? MKPolylineRenderer { c.style(r, p); r.setNeedsDisplay() }
            }
            let top = map.overlays.compactMap { $0 as? RoutePolyline }.filter { highlight.contains($0.uid) }
            map.removeOverlays(top)
            map.addOverlays(top, level: .aboveRoads)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: HeatmapMapView
        var loadedKey = ""
        var highlight: Set<String> = []

        init(_ parent: HeatmapMapView) { self.parent = parent }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let p = overlay as? RoutePolyline else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKPolylineRenderer(polyline: p)
            style(r, p)
            return r
        }

        func style(_ r: MKPolylineRenderer, _ p: RoutePolyline) {
            r.lineCap = .round
            r.lineJoin = .round
            if highlight.contains(p.uid) {
                r.strokeColor = .systemYellow; r.lineWidth = 5.5; r.alpha = 1
            } else {
                // Few routes need no stacking effect, so draw them solid and wider.
                let n = parent.routes.count
                r.strokeColor = .systemOrange
                r.lineWidth = n <= 50 ? 4 : 3
                r.alpha = !highlight.isEmpty ? 0.15 : n <= 10 ? 1 : n <= 50 ? 0.8 : 0.6
            }
        }

        @objc func tap(_ g: UITapGestureRecognizer) {
            guard let map = g.view as? MKMapView else { return }
            let pt = g.location(in: map)
            var best: (uid: String, d: CGFloat)?
            for case let p as RoutePolyline in map.overlays {
                let pts = p.points()
                let step = max(1, p.pointCount / 300)
                var i = 0
                while i < p.pointCount {
                    let cp = map.convert(pts[i].coordinate, toPointTo: map)
                    let d = hypot(cp.x - pt.x, cp.y - pt.y)
                    if d < 24, d < (best?.d ?? .greatestFiniteMagnitude) { best = (p.uid, d) }
                    i += step
                }
            }
            parent.onSelect(best?.uid)
        }
    }
}

struct MapTabView: View {
    @Query(sort: \Activity.startDate, order: .reverse) private var activities: [Activity]
    @State private var sport: Sport?
    @State private var routes: [RouteLine] = []
    @State private var selectedUID: String?
    @State private var showCourses = false
    @Environment(PeriodStore.self) private var period

    private var filtered: [Activity] {
        activities.filter { (sport == nil || $0.sport == sport) && period.contains($0.startDate) }
    }
    private var key: String { "\(sport?.rawValue ?? "all")-\(period.key)-\(filtered.count)-\(filtered.first?.uid ?? "")" }
    private var selected: Activity? { selectedUID.flatMap { u in activities.first { $0.uid == u } } }
    private var members: [Activity] {
        guard let s = selected else { return [] }
        if let c = s.courseID { return activities.filter { $0.courseID == c } }
        return [s]
    }

    var body: some View {
        NavigationStack {
            HeatmapMapView(routes: routes, routesKey: key, highlight: Set(members.map(\.uid))) { selectedUID = $0 }
                .safeAreaInset(edge: .top) {
                    VStack(spacing: 4) {
                        PeriodBar()
                        Text("\(routes.count) routes · \(Fmt.km(filtered.reduce(0) { $0 + $1.distance })) km")
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal).padding(.vertical, 8)
                    .background(.bar)
                }
                .overlay(alignment: .bottom) {
                    if let s = selected {
                        CourseCard(anchor: s, members: members) { selectedUID = nil }.padding()
                    }
                }
                .overlay {
                    if routes.isEmpty {
                        ContentUnavailableView("No routes in this period", systemImage: "map",
                                               description: Text("Choose another period, or import activities with GPS."))
                    }
                }
                .navigationTitle("Heatmap")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: Activity.self) { ActivityDetailView(activity: $0) }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            Picker("Sport", selection: $sport) {
                                Text("All").tag(Sport?.none)
                                ForEach(Sport.allCases) { Label($0.label, systemImage: $0.icon).tag(Sport?.some($0)) }
                            }
                        } label: { Image(systemName: sport?.icon ?? "line.3.horizontal.decrease.circle") }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Courses") { showCourses = true }
                    }
                }
                .sheet(isPresented: $showCourses) {
                    CoursesListView(activities: filtered) { uid in selectedUID = uid; showCourses = false }
                }
                .task(id: key) {
                    routes = filtered.compactMap { a in
                        let c = a.coordinates
                        return c.count > 1 ? RouteLine(id: a.uid, coords: c) : nil
                    }
                }
        }
    }
}

/// Summary of every activity on the tapped course.
struct CourseCard: View {
    let anchor: Activity
    let members: [Activity]
    var onClose: () -> Void

    var body: some View {
        let sorted = members.sorted { $0.movingTime < $1.movingTime }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: anchor.sport.icon)
                Text(anchor.name).font(.headline).lineLimit(2)
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
            }
            Text(members.count > 1
                 ? "\(members.count) times on this course · best \(Fmt.duration(sorted[0].movingTime)) · \(Fmt.km(anchor.distance)) km"
                 : "\(Fmt.km(anchor.distance)) km · \(Fmt.duration(anchor.movingTime))")
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(members.sorted { $0.startDate > $1.startDate }.prefix(4)) { m in
                NavigationLink(value: m) {
                    HStack {
                        Text(m.startDate, format: .dateTime.year().month().day())
                        Spacer()
                        Text(Fmt.duration(m.movingTime)).monospacedDigit()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    .font(.footnote)
                }
                .buttonStyle(.plain)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct CoursesListView: View {
    let activities: [Activity]
    var onPick: (String) -> Void

    var body: some View {
        let groups = Dictionary(grouping: activities.filter { $0.courseID != nil }) { $0.courseID! }
            .values.filter { $0.count >= 2 }.sorted { $0.count > $1.count }
        NavigationStack {
            List(groups, id: \.first!.uid) { g in
                let best = g.min { $0.movingTime < $1.movingTime }!
                Button { onPick(best.uid) } label: {
                    HStack {
                        Image(systemName: best.sport.icon).foregroundStyle(.orange)
                        VStack(alignment: .leading) {
                            Text(g.max { $0.startDate < $1.startDate }!.name).lineLimit(1)
                            Text("\(Fmt.km(best.distance)) km · best \(Fmt.duration(best.movingTime))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(g.count)×").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            .overlay {
                if groups.isEmpty {
                    ContentUnavailableView("No repeated courses", systemImage: "arrow.triangle.2.circlepath",
                                           description: Text("Routes you do twice or more are grouped automatically."))
                }
            }
            .navigationTitle("Your courses")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
