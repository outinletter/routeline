import Foundation
import Observation

enum PeriodKind: String, CaseIterable, Identifiable {
    case all, year, month, week, day, custom
    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: "All time"
        case .year: "Year"
        case .month: "Month"
        case .week: "Week"
        case .day: "Day"
        case .custom: "Date range"
        }
    }
}

/// Period selection shared by Heatmap, Activities and Trends.
@MainActor
@Observable
final class PeriodStore {
    var kind: PeriodKind = .all
    var anchor: Date = .now
    var customStart: Date = Calendar.current.date(byAdding: .month, value: -1, to: .now)!
    var customEnd: Date = .now

    private var cal: Calendar { .current }

    private var component: Calendar.Component? {
        switch kind {
        case .year: .year
        case .month: .month
        case .week: .weekOfYear
        case .day: .day
        default: nil
        }
    }

    /// nil means all time.
    var interval: DateInterval? {
        switch kind {
        case .all: return nil
        case .custom:
            let s = cal.startOfDay(for: min(customStart, customEnd))
            let e = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: max(customStart, customEnd)))!
            return DateInterval(start: s, end: e)
        default:
            return cal.dateInterval(of: component!, for: anchor)
        }
    }

    var canStep: Bool { component != nil }

    var isAtPresent: Bool {
        guard let i = interval else { return true }
        return i.end > .now
    }

    func step(_ n: Int) {
        guard let c = component, let d = cal.date(byAdding: c, value: n, to: anchor) else { return }
        anchor = d
    }

    func contains(_ date: Date) -> Bool {
        guard let i = interval else { return true }
        return date >= i.start && date < i.end
    }

    var title: String {
        guard let i = interval else { return "All time" }
        switch kind {
        case .year: return anchor.formatted(.dateTime.year())
        case .month: return anchor.formatted(.dateTime.year().month(.wide))
        case .day: return anchor.formatted(.dateTime.year().month().day().weekday())
        default:
            let end = i.end.addingTimeInterval(-1)
            return "\(i.start.formatted(.dateTime.month().day())) – \(end.formatted(.dateTime.year().month().day()))"
        }
    }

    /// Selected interval, or the last 30 days for "All time".
    var effectiveInterval: DateInterval {
        interval ?? DateInterval(start: cal.date(byAdding: .day, value: -30, to: .now)!, end: Date.now.addingTimeInterval(1))
    }

    /// The period just before `effectiveInterval` (previous year, month, week, day, or same length).
    var previousInterval: DateInterval {
        let cur = effectiveInterval
        if let c = component, let prev = cal.date(byAdding: c, value: -1, to: cur.start),
           let i = cal.dateInterval(of: c, for: prev) { return i }
        return DateInterval(start: cur.start.addingTimeInterval(-cur.duration), end: cur.start)
    }

    /// Cache key so views can refresh when the selection changes.
    var key: String { "\(kind.rawValue)-\(interval?.start.timeIntervalSince1970 ?? 0)-\(interval?.end.timeIntervalSince1970 ?? 0)" }
}
