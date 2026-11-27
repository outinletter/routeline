import SwiftUI

/// Image card for sharing an activity summary (no map, so no location is revealed).
struct ShareCardView: View {
    struct Snapshot {
        let name: String, date: Date, sport: Sport
        let stats: [(String, String)]
        @MainActor init(activity a: Activity) {
            name = a.name; date = a.startDate; sport = a.sport
            var s: [(String, String)] = [("Distance", "\(Fmt.km(a.distance)) km"), ("Time", Fmt.duration(a.movingTime))]
            if a.sport == .ride {
                s.append(("Speed", "\(Fmt.kmh(a.avgSpeed)) km/h"))
                if let np = a.normalizedPower { s.append(("NP", "\(Int(np)) W")) }
            } else {
                s.append(("Pace", "\(Fmt.paceFromSpeed(a.avgSpeed)) /km"))
                if let g = a.gradeAdjustedSpeed { s.append(("GAP", "\(Fmt.paceFromSpeed(g)) /km")) }
            }
            s.append(("Climbing", "\(Int(a.elevationGain)) m"))
            s.append(("Load", "\(Int(a.load.rounded()))"))
            stats = s
        }
    }

    let snapshot: Snapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Image(systemName: snapshot.sport.icon).font(.title)
                VStack(alignment: .leading) {
                    Text(snapshot.name).font(.title2.bold())
                    Text(snapshot.date, format: .dateTime.year().month().day()).font(.subheadline).opacity(0.8)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 14) {
                ForEach(snapshot.stats, id: \.0) { k, v in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(k.uppercased()).font(.caption2.bold()).opacity(0.7)
                        Text(v).font(.title3.bold()).monospacedDigit()
                    }
                }
            }
            HStack {
                Spacer()
                Text("RidgeLine").font(.footnote.bold()).opacity(0.8)
            }
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(width: 360)
        .background(LinearGradient(colors: [Color(red: 0.12, green: 0.12, blue: 0.2), Color(red: 0.95, green: 0.45, blue: 0.15)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}
