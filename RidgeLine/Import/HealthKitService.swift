import Foundation
import HealthKit
import CoreLocation

struct Wellness: Identifiable, Sendable {
    var id: Date { date }
    let date: Date
    var hrv: Double?
    var restingHR: Double?
    var sleepHours: Double?
}

/// Reads workouts and recovery data from Apple Health. Read-only.
final class HealthKitService: @unchecked Sendable {
    static let shared = HealthKitService()
    let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        [HKObjectType.workoutType(), HKSeriesType.workoutRoute(),
         HKQuantityType(.heartRate), HKQuantityType(.heartRateVariabilitySDNN),
         HKQuantityType(.restingHeartRate), HKQuantityType(.bodyMass),
         HKQuantityType(.cyclingPower), HKCategoryType(.sleepAnalysis)]
    }

    func requestAuthorization() async throws {
        try await store.requestAuthorization(toShare: [], read: readTypes)
    }

    // MARK: Workouts

    func workouts(since: Date) async throws -> [HKWorkout] {
        let kinds = NSCompoundPredicate(orPredicateWithSubpredicates: [
            HKQuery.predicateForWorkouts(with: .cycling),
            HKQuery.predicateForWorkouts(with: .running),
        ])
        let pred = NSCompoundPredicate(andPredicateWithSubpredicates: [
            kinds, HKQuery.predicateForSamples(withStart: since, end: nil),
        ])
        let d = HKSampleQueryDescriptor(predicates: [.workout(pred)],
                                        sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)])
        return try await d.result(for: store)
    }

    func parsed(_ w: HKWorkout) async -> ParsedActivity {
        let start = w.startDate
        let sport: Sport = w.workoutActivityType == .running ? .run : .ride
        var bySecond: [Int: Sample] = [:]
        func update(_ date: Date, _ f: (inout Sample) -> Void) {
            let t = Int(date.timeIntervalSince(start))
            guard t >= 0 else { return }
            var s = bySecond[t] ?? Sample(t: Double(t))
            f(&s)
            bySecond[t] = s
        }

        for loc in await routeLocations(w) {
            update(loc.timestamp) {
                $0.lat = loc.coordinate.latitude
                $0.lon = loc.coordinate.longitude
                $0.alt = loc.altitude
                if loc.speed >= 0 { $0.speed = loc.speed }
            }
        }
        let bpm = HKUnit.count().unitDivided(by: .minute())
        for (date, v) in await quantitySeries(.heartRate, unit: bpm, w) { update(date) { $0.hr = v } }
        if sport == .ride {
            for (date, v) in await quantitySeries(.cyclingPower, unit: .watt(), w) { update(date) { $0.power = v } }
        }

        var samples = bySecond.keys.sorted().compactMap { bySecond[$0] }
        let total = w.totalDistance?.doubleValue(for: .meter()) ?? 0
        let hasGPS = samples.contains { $0.lat != nil }
        if samples.count < 2 {
            samples = [Sample(t: 0, dist: 0), Sample(t: max(w.duration, 60), dist: total)]
        } else if !hasGPS && total > 0 {
            // Indoor or no route: spread the total distance over time.
            let dur = max(w.duration, 1)
            for i in samples.indices { samples[i].dist = total * min(samples[i].t / dur, 1) }
        }
        let temp = (w.metadata?[HKMetadataKeyWeatherTemperature] as? HKQuantity)?.doubleValue(for: .degreeCelsius())
        return ParsedActivity(sport: sport, name: ActivityFactory.defaultName(sport, start),
                              startDate: start, samples: samples, source: "Apple Health",
                              externalID: "hk-\(w.uuid.uuidString)", temperature: temp)
    }

    private func quantitySeries(_ id: HKQuantityTypeIdentifier, unit: HKUnit, _ w: HKWorkout) async -> [(Date, Double)] {
        let pred = HKQuery.predicateForSamples(withStart: w.startDate, end: w.endDate, options: .strictStartDate)
        let d = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: pred)],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
        guard let r = try? await d.result(for: store) else { return [] }
        return r.map { ($0.startDate, $0.quantity.doubleValue(for: unit)) }
    }

    private func routeLocations(_ w: HKWorkout) async -> [CLLocation] {
        let d = HKSampleQueryDescriptor(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: w))],
                                        sortDescriptors: [])
        guard let routes = try? await d.result(for: store) else { return [] }
        var all: [CLLocation] = []
        for r in routes { all += await locations(of: r) }
        return all
    }

    private func locations(of route: HKWorkoutRoute) async -> [CLLocation] {
        await withCheckedContinuation { cont in
            var acc: [CLLocation] = []
            var finished = false
            let q = HKWorkoutRouteQuery(route: route) { _, locs, done, error in
                if let locs { acc += locs }
                if (done || error != nil) && !finished {
                    finished = true
                    cont.resume(returning: acc)
                }
            }
            store.execute(q)
        }
    }

    // MARK: Recovery

    func wellness(days: Int) async -> [Wellness] {
        let cal = Calendar.current
        let end = Date()
        let start = cal.date(byAdding: .day, value: -days, to: cal.startOfDay(for: end))!
        async let hrv = dailyAverage(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), start, end)
        async let rhr = dailyAverage(.restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), start, end)
        async let sleep = sleepHours(start, end)
        let (h, r, s) = await (hrv, rhr, sleep)
        let allDays = Set(h.keys).union(r.keys).union(s.keys).sorted()
        return allDays.map { Wellness(date: $0, hrv: h[$0], restingHR: r[$0], sleepHours: s[$0]) }
    }

    func latestBodyMass() async -> Double? {
        let d = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.bodyMass))],
                                        sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        return try? await d.result(for: store).first?.quantity.doubleValue(for: .gramUnit(with: .kilo))
    }

    private func dailyAverage(_ id: HKQuantityTypeIdentifier, unit: HKUnit, _ start: Date, _ end: Date) async -> [Date: Double] {
        let pred = HKQuery.predicateForSamples(withStart: start, end: end)
        let d = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: pred),
            options: .discreteAverage, anchorDate: start, intervalComponents: DateComponents(day: 1))
        guard let col = try? await d.result(for: store) else { return [:] }
        var out: [Date: Double] = [:]
        col.enumerateStatistics(from: start, to: end) { s, _ in
            if let q = s.averageQuantity() { out[Calendar.current.startOfDay(for: s.startDate)] = q.doubleValue(for: unit) }
        }
        return out
    }

    /// Hours asleep per night, keyed by the day the night ended.
    /// Uses the source with the most sleep per day to avoid double counting watch + phone.
    private func sleepHours(_ start: Date, _ end: Date) async -> [Date: Double] {
        let pred = HKQuery.predicateForSamples(withStart: start, end: end)
        let d = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: pred)],
                                        sortDescriptors: [])
        guard let samples = try? await d.result(for: store) else { return [:] }
        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        var perSource: [Date: [String: Double]] = [:]
        for s in samples where asleep.contains(s.value) {
            let day = Calendar.current.startOfDay(for: s.endDate)
            let src = s.sourceRevision.source.bundleIdentifier
            perSource[day, default: [:]][src, default: 0] += s.endDate.timeIntervalSince(s.startDate) / 3600
        }
        return perSource.mapValues { $0.values.max() ?? 0 }
    }
}
