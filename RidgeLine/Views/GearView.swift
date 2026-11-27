import SwiftUI
import SwiftData

struct GearView: View {
    @Query(sort: \Gear.createdAt) private var gears: [Gear]
    @Environment(\.modelContext) private var context
    @State private var showAdd = false

    var body: some View {
        List {
            ForEach(gears) { GearRow(gear: $0, all: gears) }
                .onDelete { idx in idx.forEach { context.delete(gears[$0]) } }
        }
        .overlay {
            if gears.isEmpty {
                ContentUnavailableView("No gear", systemImage: "bicycle",
                                       description: Text("Add a bike, chain, tires or running shoes to track distance and get replacement reminders."))
            }
        }
        .navigationTitle("Gear")
        .toolbar { Button { showAdd = true } label: { Image(systemName: "plus") } }
        .sheet(isPresented: $showAdd) { AddGearView() }
    }
}

private struct GearRow: View {
    @Bindable var gear: Gear
    let all: [Gear]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: gear.sport.icon).foregroundStyle(.orange)
                Text(gear.name).font(.body.weight(.medium)).lineLimit(2)
                Spacer(minLength: 8)
                Text(gear.limitKm > 0 ? "\(Int(gear.totalKm)) / \(Int(gear.limitKm)) km" : "\(Int(gear.totalKm)) km")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
            }
            ProgressView(value: min(gear.wear, 1))
                .tint(gear.wear >= 1 ? .red : gear.wear >= 0.9 ? .orange : .green)
            Text(statsLine).font(.caption).foregroundStyle(.secondary)
            if let p = prediction { Text(p).font(.caption).foregroundStyle(.secondary) }
            Toggle("Default for new \(gear.sport.label.lowercased())s", isOn: Binding(
                get: { gear.isDefault },
                set: { on in
                    if on { all.filter { $0.sportRaw == gear.sportRaw }.forEach { $0.isDefault = false } }
                    gear.isDefault = on
                }))
                .font(.caption)
            Toggle("Retired", isOn: $gear.retired).font(.caption)
        }
        .padding(.vertical, 4)
    }

    /// 24. Performance on this gear.
    private var statsLine: String {
        let acts = gear.activities ?? []
        guard !acts.isEmpty else { return "No activities yet" }
        let dist = acts.reduce(0) { $0 + $1.distance }, time = acts.reduce(0) { $0 + $1.movingTime }
        let speed = time > 0 ? dist / time : 0
        let pace = gear.sport == .ride ? "\(Fmt.kmh(speed)) km/h" : "\(Fmt.paceFromSpeed(speed))/km"
        let hr = Series.mean(acts.compactMap(\.avgHR)).map { " · HR \(Int($0))" } ?? ""
        let ef = Series.mean(acts.compactMap(\.efficiency)).map { String(format: " · EF %.2f", $0) } ?? ""
        return "\(acts.count) sessions · \(pace)\(hr)\(ef)"
    }

    /// 25. Replacement date from the last 60 days of use.
    private var prediction: String? {
        guard gear.limitKm > 0, !gear.retired else { return nil }
        let since = Date.now.addingTimeInterval(-60 * 86400)
        let perDay = (gear.activities ?? []).filter { $0.startDate >= since }.reduce(0) { $0 + $1.distance } / 1000 / 60
        let remaining = gear.limitKm - gear.totalKm
        if remaining <= 0 { return "Past its replacement distance." }
        guard perDay > 0.05 else { return "Not used in the last 60 days." }
        let date = Date.now.addingTimeInterval(remaining / perDay * 86400)
        return "At your current use (\(Int(perDay * 7)) km/week), replace around \(date.formatted(.dateTime.year().month().day()))."
    }
}

private struct AddGearView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var gears: [Gear]
    @State private var name = ""
    @State private var sport: Sport = .ride
    @State private var limitKm = 5000.0
    @State private var isDefault = true

    private let presets: [(String, Sport, Double)] = [
        ("Chain", .ride, 3000), ("Tires", .ride, 5000), ("Brake pads", .ride, 2000), ("Bike", .ride, 0), ("Running shoes", .run, 700),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    Picker("Sport", selection: $sport) { ForEach(Sport.allCases) { Text($0.label).tag($0) } }
                    NumberField(title: "Replace after", value: $limitKm, unit: "km")
                    Toggle("Use for new activities", isOn: $isDefault)
                }
                Section("Typical") {
                    ForEach(presets, id: \.0) { p in
                        Button("\(p.0)\(p.2 > 0 ? " · \(Int(p.2)) km" : "")") { name = p.0; sport = p.1; limitKm = p.2 }
                    }
                }
            }
            .navigationTitle("Add gear")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if isDefault { gears.filter { $0.sport == sport }.forEach { $0.isDefault = false } }
                        context.insert(Gear(name: name.trimmingCharacters(in: .whitespaces), sport: sport, limitKm: limitKm, isDefault: isDefault))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
