import Foundation

/// One recorded point. `t` is seconds from the activity start.
struct Sample: Codable, Sendable {
    var t: Double
    var lat: Double? = nil
    var lon: Double? = nil
    var alt: Double? = nil
    var hr: Double? = nil
    var power: Double? = nil
    var cadence: Double? = nil
    var speed: Double? = nil
    var dist: Double? = nil
    var temp: Double? = nil
}

enum Sport: String, Codable, CaseIterable, Identifiable, Sendable {
    case ride, run
    var id: String { rawValue }
    var label: String { self == .ride ? "Ride" : "Run" }
    var icon: String { self == .ride ? "bicycle" : "figure.run" }
}

/// Raw activity produced by an importer, before analysis.
struct ParsedActivity: Sendable {
    var sport: Sport
    var name: String
    var startDate: Date
    var samples: [Sample]
    var source: String
    var externalID: String
    /// Ambient temperature (°C) when the source gives one per workout (Apple Health weather metadata).
    var temperature: Double? = nil
}
