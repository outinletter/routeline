import Foundation
import SwiftData

/// A bike, component or pair of shoes whose distance is tracked.
@Model
final class Gear {
    var name: String
    var sportRaw: String
    var limitKm: Double
    var isDefault: Bool
    var retired: Bool
    var createdAt: Date
    @Relationship(deleteRule: .nullify, inverse: \Activity.gear) var activities: [Activity]? = []

    init(name: String, sport: Sport, limitKm: Double, isDefault: Bool) {
        self.name = name
        self.sportRaw = sport.rawValue
        self.limitKm = limitKm
        self.isDefault = isDefault
        self.retired = false
        self.createdAt = .now
    }

    var sport: Sport { Sport(rawValue: sportRaw) ?? .ride }
    var totalKm: Double { (activities ?? []).reduce(0) { $0 + $1.distance } / 1000 }
    var wear: Double { limitKm > 0 ? totalKm / limitKm : 0 }
}
