import SwiftUI
import SwiftData

struct SettingsView: View {
    @AppStorage(ProfileKey.ftp) private var ftp = 200.0
    @AppStorage(ProfileKey.lthr) private var lthr = 165.0
    @AppStorage(ProfileKey.maxHR) private var maxHR = 185.0
    @AppStorage(ProfileKey.restHR) private var restHR = 55.0
    @AppStorage(ProfileKey.weight) private var weight = 70.0
    @AppStorage(ProfileKey.thresholdPace) private var thresholdPace = 300.0
    @AppStorage(ProfileKey.appearance) private var appearance = "system"
    @Environment(ImportCoordinator.self) private var importer
    @Environment(\.modelContext) private var context
    @Query private var activities: [Activity]
    @State private var confirmDelete = false
    @State private var paceText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $appearance) {
                        Text("System").tag("system")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    ImportControls()
                } header: {
                    Text("Import")
                } footer: {
                    Text("Strava: Settings → My Account → Download or Delete Your Account → Request your archive. Unzip it and choose the “activities” folder. FIT, GPX and .fit.gz files are supported; duplicates are skipped.")
                }

                Section {
                    NumberField(title: "FTP", value: $ftp, unit: "W")
                    NumberField(title: "Threshold HR", value: $lthr, unit: "bpm")
                    NumberField(title: "Max HR", value: $maxHR, unit: "bpm")
                    NumberField(title: "Resting HR", value: $restHR, unit: "bpm")
                    NumberField(title: "Weight", value: $weight, unit: "kg")
                    LabeledContent("Threshold pace") {
                        HStack(spacing: 4) {
                            TextField("m:ss", text: $paceText)
                                .multilineTextAlignment(.trailing)
                                .keyboardType(.numbersAndPunctuation)
                                .frame(minWidth: 48, maxWidth: 96)
                                .onSubmit(savePace)
                            Text("/km").foregroundStyle(.secondary).fixedSize()
                        }
                    }
                    Button("Recalculate all activities") {
                        savePace()
                        Task { await importer.recalculate(context: context) }
                    }
                    .disabled(importer.isRunning || activities.isEmpty)
                } header: {
                    Text("Athlete profile")
                } footer: {
                    Text("Threshold HR and FTP drive every load and zone. After changing values, tap Recalculate.")
                }

                Section {
                    Button("Load 2-year sample training") {
                        Task { await importer.loadSamples(context: context) }
                    }
                    .disabled(importer.isRunning)
                    if activities.contains(where: { $0.source == SampleData.source }) {
                        Button("Remove sample activities", role: .destructive) { importer.removeSamples(context: context) }
                    }
                } header: {
                    Text("Sample data")
                } footer: {
                    Text("Adds about two years of training (≈350 sessions): weekday rides and runs on Han River paths and weekend long rides on national bike-route sections. Routes are real; time, power, heart rate and altitude are simulated. Takes up to 30 seconds. Loading again replaces the previous samples; your own data is not changed. \(SampleData.attribution).")
                }

                Section("Equipment") {
                    NavigationLink("Bikes, parts & shoes") { GearView() }
                }

                Section {
                    LabeledContent("Activities", value: "\(activities.count)")
                    Button("Delete all data", role: .destructive) { confirmDelete = true }
                } header: {
                    Text("Data")
                } footer: {
                    Text("Everything stays on this iPhone. RouteLine has no account and no server.")
                }

                Section {
                    Link("Privacy Policy", destination: URL(string: "https://outinletter.github.io/privacy-policy/routeline.html")!)
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                } header: {
                    Text("About")
                } footer: {
                    Text("Readiness, load and other metrics are training estimates, not medical advice.")
                }
            }
            .navigationTitle("Settings")
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { savePace(); UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
            }
            .onAppear { paceText = Fmt.pace(thresholdPace) }
            .confirmationDialog("Delete all activities and gear?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete all", role: .destructive) {
                    try? context.delete(model: Activity.self)
                    try? context.delete(model: Gear.self)
                    try? context.save()
                }
            } message: {
                Text("This cannot be undone. Your files and Apple Health data are not affected.")
            }
        }
    }

    private func savePace() {
        let parts = paceText.split(separator: ":").compactMap { Double($0) }
        if parts.count == 2, parts[1] < 60 { thresholdPace = parts[0] * 60 + parts[1] }
        paceText = Fmt.pace(thresholdPace)
    }
}
