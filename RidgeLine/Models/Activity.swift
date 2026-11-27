import Foundation
import SwiftData
import CoreLocation

/// Analysis result for one activity, computed off the main thread.
struct ActivityDraft: Sendable {
    var uid: String
    var sport: Sport
    var name: String
    var startDate: Date
    var elapsed: Double
    var movingTime: Double
    var distance: Double
    var elevationGain: Double
    var avgHR: Double?
    var maxHR: Double?
    var avgPower: Double?
    var normalizedPower: Double?
    var avgCadence: Double?
    var gradeAdjustedSpeed: Double?
    var load: Double
    var loadMethod: String
    var intensity: Double?
    var decoupling: Double?
    var efficiency: Double?
    var aerobicOutput: Double?
    var avgTemp: Double?
    var powerCurve: [Double]
    var runBests: [Double]
    var zoneTimes: [Double]
    var zoneBasis: String
    var source: String
    var samplesData: Data?
    var routeData: Data?
}

@Model
final class Activity {
    @Attribute(.unique) var uid: String
    var sportRaw: String
    var name: String
    var startDate: Date
    var elapsed: Double
    var movingTime: Double
    var distance: Double
    var elevationGain: Double
    var avgHR: Double?
    var maxHR: Double?
    var avgPower: Double?
    var normalizedPower: Double?
    var avgCadence: Double?
    var gradeAdjustedSpeed: Double?
    var load: Double
    var loadMethod: String
    var intensity: Double?
    var decoupling: Double?
    var efficiency: Double?
    /// Mean power (W) or grade-adjusted speed (m/s) while heart rate sat in 80–88% of LTHR.
    var aerobicOutput: Double?
    var avgTemp: Double?
    /// Best mean power for `PowerAnalysis.curveDurations`.
    var powerCurve: [Double]
    /// Best times (s) for `RunAnalysis.bestDistances`, 0 when not covered.
    var runBests: [Double]
    /// Seconds in low / moderate / high intensity.
    var zoneTimes: [Double]
    var zoneBasis: String
    var source: String
    var courseID: String?
    var gear: Gear?
    @Attribute(.externalStorage) var samplesData: Data?
    @Attribute(.externalStorage) var routeData: Data?

    init(draft d: ActivityDraft) {
        uid = d.uid
        sportRaw = d.sport.rawValue
        name = d.name
        startDate = d.startDate
        elapsed = d.elapsed
        movingTime = d.movingTime
        distance = d.distance
        elevationGain = d.elevationGain
        avgHR = d.avgHR
        maxHR = d.maxHR
        avgPower = d.avgPower
        normalizedPower = d.normalizedPower
        avgCadence = d.avgCadence
        gradeAdjustedSpeed = d.gradeAdjustedSpeed
        load = d.load
        loadMethod = d.loadMethod
        intensity = d.intensity
        decoupling = d.decoupling
        efficiency = d.efficiency
        aerobicOutput = d.aerobicOutput
        avgTemp = d.avgTemp
        powerCurve = d.powerCurve
        runBests = d.runBests
        zoneTimes = d.zoneTimes
        zoneBasis = d.zoneBasis
        source = d.source
        samplesData = d.samplesData
        routeData = d.routeData
    }

    /// Re-applies metrics after the athlete profile changed.
    func apply(_ d: ActivityDraft) {
        movingTime = d.movingTime
        distance = d.distance
        elevationGain = d.elevationGain
        avgPower = d.avgPower
        normalizedPower = d.normalizedPower
        gradeAdjustedSpeed = d.gradeAdjustedSpeed
        load = d.load
        loadMethod = d.loadMethod
        intensity = d.intensity
        decoupling = d.decoupling
        efficiency = d.efficiency
        aerobicOutput = d.aerobicOutput
        if let t = d.avgTemp { avgTemp = t }
        powerCurve = d.powerCurve
        runBests = d.runBests
        zoneTimes = d.zoneTimes
        zoneBasis = d.zoneBasis
    }
}

extension Activity {
    var sport: Sport { Sport(rawValue: sportRaw) ?? .ride }

    var samples: [Sample] {
        guard let d = samplesData else { return [] }
        return (try? JSONDecoder().decode([Sample].self, from: d)) ?? []
    }

    /// Simplified route as [lat, lon] pairs.
    var route: [[Double]] {
        guard let d = routeData else { return [] }
        return (try? JSONDecoder().decode([[Double]].self, from: d)) ?? []
    }

    var coordinates: [CLLocationCoordinate2D] {
        route.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) }
    }

    var avgSpeed: Double { movingTime > 0 ? distance / movingTime : 0 }
}
