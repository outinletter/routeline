import Foundation
import SwiftData
import Observation

@MainActor
@Observable
final class ImportCoordinator {
    var isRunning = false
    var status: String?

    func importFiles(_ urls: [URL], context: ModelContext) async {
        isRunning = true
        defer { isRunning = false }
        status = "Reading files…"
        let profile = Profile.current
        let scoped = urls.map { ($0, $0.startAccessingSecurityScopedResource()) }
        let drafts: [ActivityDraft] = await Task.detached(priority: .userInitiated) {
            FileImportService.collectFiles(urls)
                .compactMap { FileImportService.parse(url: $0) }
                .compactMap { ActivityFactory.draft(from: $0, profile: profile) }
        }.value
        for (url, ok) in scoped where ok { url.stopAccessingSecurityScopedResource() }
        let added = insert(drafts, context: context)
        status = drafts.isEmpty
            ? "No readable FIT or GPX activities found."
            : "Imported \(added) activities. \(drafts.count - added) duplicates skipped."
    }

    func importHealth(context: ModelContext) async {
        let hk = HealthKitService.shared
        guard hk.isAvailable else { status = "Apple Health is not available on this device."; return }
        isRunning = true
        defer { isRunning = false }
        do { try await hk.requestAuthorization() } catch {
            status = "Apple Health access failed: \(error.localizedDescription)"
            return
        }
        UserDefaults.standard.set(true, forKey: ProfileKey.healthConnected)
        status = "Reading workouts…"
        let workouts = (try? await hk.workouts(since: .distantPast)) ?? []
        let known = Set(((try? context.fetch(FetchDescriptor<Activity>())) ?? []).map(\.uid))
        let todo = workouts.filter { !known.contains("hk-\($0.uuid.uuidString)") }
        let profile = Profile.current
        var drafts: [ActivityDraft] = []
        for (i, w) in todo.enumerated() {
            status = "Reading workout \(i + 1) of \(todo.count)…"
            let parsed = await hk.parsed(w)
            if let d = await Task.detached(operation: { ActivityFactory.draft(from: parsed, profile: profile) }).value {
                drafts.append(d)
            }
        }
        if let kg = await hk.latestBodyMass() { UserDefaults.standard.set(kg, forKey: ProfileKey.weight) }
        let added = insert(drafts, context: context)
        status = "Added \(added) workouts from Apple Health."
    }

    /// Generates the Han River demo activities.
    func loadSamples(context: ModelContext) async {
        isRunning = true
        defer { isRunning = false }
        status = "Creating sample activities…"
        removeSamples(context: context) // replace any earlier sample set
        let profile = Profile.current
        let drafts = await Task.detached(priority: .userInitiated) {
            SampleData.make().compactMap { ActivityFactory.draft(from: $0, profile: profile) }
        }.value
        let added = insert(drafts, context: context)
        status = "Added \(added) sample activities (two years, simulated on real bike routes)."
    }

    func removeSamples(context: ModelContext) {
        let samples = ((try? context.fetch(FetchDescriptor<Activity>())) ?? []).filter { $0.source == SampleData.source }
        samples.forEach { context.delete($0) }
        try? context.save()
        status = "Removed \(samples.count) sample activities."
    }

    /// Recomputes load and zones for every activity after the profile changed.
    func recalculate(context: ModelContext) async {
        isRunning = true
        defer { isRunning = false }
        status = "Recalculating…"
        let all = (try? context.fetch(FetchDescriptor<Activity>())) ?? []
        let inputs = all.map { ($0.uid, $0.sport, $0.name, $0.startDate, $0.source, $0.samplesData) }
        let profile = Profile.current
        let drafts: [String: ActivityDraft] = await Task.detached(priority: .userInitiated) {
            var out: [String: ActivityDraft] = [:]
            for (uid, sport, name, start, source, data) in inputs {
                guard let data, let samples = try? JSONDecoder().decode([Sample].self, from: data) else { continue }
                let p = ParsedActivity(sport: sport, name: name, startDate: start, samples: samples, source: source, externalID: uid)
                out[uid] = ActivityFactory.draft(from: p, profile: profile)
            }
            return out
        }.value
        for a in all { if let d = drafts[a.uid] { a.apply(d) } }
        try? context.save()
        status = "Recalculated \(drafts.count) activities."
    }

    /// Inserts new activities, skipping duplicates (same sport within 2 minutes),
    /// assigning default gear and grouping repeated courses.
    @discardableResult
    func insert(_ drafts: [ActivityDraft], context: ModelContext) -> Int {
        var known = (try? context.fetch(FetchDescriptor<Activity>())) ?? []
        let gears = (try? context.fetch(FetchDescriptor<Gear>())) ?? []
        var added = 0
        for d in drafts.sorted(by: { $0.startDate < $1.startDate }) {
            let duplicate = known.contains {
                $0.uid == d.uid || ($0.sportRaw == d.sport.rawValue && abs($0.startDate.timeIntervalSince(d.startDate)) < 120)
            }
            if duplicate { continue }
            let a = Activity(draft: d)
            context.insert(a)
            a.gear = gears.first { $0.isDefault && !$0.retired && $0.sportRaw == d.sport.rawValue }
            a.courseID = CourseMatcher.match(a, among: known)
            known.append(a)
            added += 1
        }
        try? context.save()
        return added
    }
}

@MainActor
@Observable
final class WellnessStore {
    var days: [Wellness] = []
    var loaded = false

    func refresh(days count: Int = 60) async {
        let hk = HealthKitService.shared
        guard hk.isAvailable else { return }
        try? await hk.requestAuthorization()
        days = await hk.wellness(days: count)
        loaded = true
    }
}
