import SwiftUI

/// All time / year / month / week / day / date range, with previous and next arrows.
struct PeriodBar: View {
    @Environment(PeriodStore.self) private var period

    var body: some View {
        @Bindable var period = period
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Menu {
                    Picker("Period", selection: $period.kind) {
                        ForEach(PeriodKind.allCases) { Text($0.label).tag($0) }
                    }
                } label: {
                    Label(period.kind.label, systemImage: "calendar")
                        .font(.subheadline.weight(.medium))
                }
                Spacer()
                if period.canStep {
                    Button { period.step(-1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Previous period")
                    Text(period.title).font(.subheadline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
                    Button { period.step(1) } label: { Image(systemName: "chevron.right") }
                        .disabled(period.isAtPresent)
                        .accessibilityLabel("Next period")
                } else if period.kind == .all {
                    Text("All time").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if period.kind == .custom {
                HStack {
                    DatePicker("From", selection: $period.customStart, in: ...Date.now, displayedComponents: .date)
                        .labelsHidden()
                    Text("–")
                    DatePicker("To", selection: $period.customEnd, in: ...Date.now, displayedComponents: .date)
                        .labelsHidden()
                    Spacer()
                }
            }
        }
        .buttonStyle(.borderless)
        .onChange(of: period.kind) { period.anchor = .now }
    }
}
