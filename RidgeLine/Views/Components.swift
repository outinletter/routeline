import SwiftUI
import SwiftData
import Charts

/// Numeric entry row in a Form: label on the left, editable value and unit on the right.
struct NumberField: View {
    let title: String
    @Binding var value: Double
    var unit: String = ""

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(title, value: $value, format: .number.precision(.fractionLength(0...1)))
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.decimalPad)
                    .frame(minWidth: 48, maxWidth: 96)
                if !unit.isEmpty { Text(unit).foregroundStyle(.secondary).fixedSize() }
            }
        }
    }
}

/// Power-curve x-axis on a log scale with a few readable marks instead of 17 crowded labels.
enum PowerAxis {
    static let marks: [Int] = [5, 60, 300, 1200, 3600]
    static func x(_ seconds: Int) -> Double { log10(Double(seconds)) }
}

extension View {
    func powerCurveAxis() -> some View {
        chartXAxis {
            AxisMarks(values: PowerAxis.marks.map(PowerAxis.x)) { v in
                AxisGridLine()
                AxisValueLabel {
                    if let d = v.as(Double.self) { Text(PowerAnalysis.label(Int(pow(10, d).rounded()))) }
                }
            }
        }
        .chartXScale(domain: 0...log10(7200.0))
    }
}

enum Fmt {
    static func duration(_ s: Double) -> String {
        let t = Int(s.rounded()), h = t / 3600, m = (t % 3600) / 60, sec = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
    static func km(_ m: Double) -> String { String(format: "%.1f", m / 1000) }
    static func pace(_ secPerKm: Double) -> String {
        guard secPerKm.isFinite, secPerKm > 0, secPerKm < 3600 else { return "–" }
        let t = Int(secPerKm.rounded())
        return String(format: "%d:%02d", t / 60, t % 60)
    }
    static func paceFromSpeed(_ v: Double) -> String { v > 0 ? pace(1000 / v) : "–" }
    static func kmh(_ v: Double) -> String { String(format: "%.1f", v * 3.6) }
    static func int(_ v: Double?) -> String { v.map { String(Int($0.rounded())) } ?? "–" }
}

/// Adaptive columns for metric tiles: as many as fit, never squeezed below a readable width.
let metricColumns = [GridItem(.adaptive(minimum: 104), spacing: 8)]

struct Card<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var info: MetricInfo? = nil
    @ViewBuilder var content: Content
    @State private var showInfo = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if info != nil {
                    Button { showInfo = true } label: { Image(systemName: "questionmark.circle") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .accessibilityLabel("What is \(title)?")
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .sheet(isPresented: $showInfo) { if let info { MetricInfoSheet(info: info) } }
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var unit: String = ""
    var info: MetricInfo? = nil
    @State private var showInfo = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2).minimumScaleFactor(0.85).fixedSize(horizontal: false, vertical: true)
                if info != nil { Image(systemName: "info.circle").font(.caption2).foregroundStyle(.secondary) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                if !unit.isEmpty { Text(unit).font(.caption).foregroundStyle(.secondary).lineLimit(1).fixedSize() }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
        .padding(10)
        .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .contentShape(Rectangle())
        .onTapGesture { if info != nil { showInfo = true } }
        .sheet(isPresented: $showInfo) { if let info { MetricInfoSheet(info: info) } }
    }
}

struct MetricInfoSheet: View {
    let info: MetricInfo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(info.summary)
                    Text("How to read it").font(.headline)
                    Text(info.howToRead)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle(info.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ActivityRow: View {
    let activity: Activity

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: activity.sport.icon)
                .font(.title3).foregroundStyle(.orange).frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.name).font(.body.weight(.medium)).lineLimit(1)
                Text(activity.startDate, format: .dateTime.year().month().day().hour().minute())
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Fmt.km(activity.distance)) km").font(.subheadline).monospacedDigit()
                Text("\(Fmt.duration(activity.movingTime)) · \(Int(activity.load.rounded()))")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }
}

/// Import buttons shared by Today (empty state) and Settings.
struct ImportControls: View {
    @Environment(ImportCoordinator.self) private var importer
    @Environment(\.modelContext) private var context
    @State private var showPicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                Task { await importer.importHealth(context: context) }
            } label: {
                Label("Import from Apple Health", systemImage: "heart.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            Button { showPicker = true } label: {
                Label("Import FIT / GPX files or a folder", systemImage: "folder.badge.plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            if importer.isRunning { ProgressView().frame(maxWidth: .infinity) }
            if let s = importer.status { Text(s).font(.footnote).foregroundStyle(.secondary) }
        }
        .disabled(importer.isRunning)
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { Task { await importer.importFiles(urls, context: context) } }
        }
    }
}
