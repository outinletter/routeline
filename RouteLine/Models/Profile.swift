import Foundation

enum ProfileKey {
    static let ftp = "profile.ftp"
    static let lthr = "profile.lthr"
    static let maxHR = "profile.maxHR"
    static let restHR = "profile.restHR"
    static let weight = "profile.weight"
    static let thresholdPace = "profile.thresholdPace" // seconds per km
    static let healthConnected = "health.connected"
    static let appearance = "app.appearance" // "system", "light", "dark"
}

/// Athlete thresholds used by every calculation.
struct Profile: Sendable {
    var ftp: Double
    var lthr: Double
    var maxHR: Double
    var restHR: Double
    var weight: Double
    var thresholdPace: Double

    var thresholdSpeed: Double { 1000 / max(thresholdPace, 120) }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            ProfileKey.ftp: 200.0,
            ProfileKey.lthr: 165.0,
            ProfileKey.maxHR: 185.0,
            ProfileKey.restHR: 55.0,
            ProfileKey.weight: 70.0,
            ProfileKey.thresholdPace: 300.0,
        ])
    }

    static var current: Profile {
        let d = UserDefaults.standard
        return Profile(ftp: d.double(forKey: ProfileKey.ftp),
                       lthr: d.double(forKey: ProfileKey.lthr),
                       maxHR: d.double(forKey: ProfileKey.maxHR),
                       restHR: d.double(forKey: ProfileKey.restHR),
                       weight: d.double(forKey: ProfileKey.weight),
                       thresholdPace: d.double(forKey: ProfileKey.thresholdPace))
    }
}
