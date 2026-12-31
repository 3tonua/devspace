import DevSpaceCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("Scanning") {
                Toggle("Include the standard Xcode DerivedData folder after I enable it", isOn: $model.includeStandardDerivedData)
                    .disabled(model.isDemo)
                    .onChange(of: model.includeStandardDerivedData) { _, _ in
                        model.persistSettings()
                    }
                Text("DevSpace measures only folders you choose, plus this standard location when enabled. It never scans your home folder on its own.")
                    .foregroundStyle(.secondary)
                HStack {
                    Text("Protect items modified in the last")
                    Slider(value: $model.recentMinutes, in: 5...180, step: 5)
                    Text("\(Int(model.recentMinutes)) min")
                        .monospacedDigit()
                        .frame(width: 56, alignment: .trailing)
                }
                .disabled(model.isDemo)
                .onChange(of: model.recentMinutes) { _, _ in
                    model.persistSettings()
                }
                Text("Last modified is not last use. Recent items stay protected.")
                    .foregroundStyle(.secondary)
            }
            Section("Pinned projects") {
                if model.pinnedProjectPaths.isEmpty {
                    Text("None")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.pinnedProjectPaths, id: \.self) { path in
                    HStack {
                        Text(path)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("Remove") {
                            model.pinnedProjectPaths.removeAll { $0 == path }
                            model.persistSettings()
                        }
                        .disabled(model.isDemo)
                    }
                }
            }
            Section("Trash") {
                Text("System Trash is disabled in this 0.1.0 candidate because safe move behavior has not been confirmed by a person. DevSpace still measures folders, explains protection reasons and can Reveal in Finder. Demo mode can rehearse fictional cleanup. Tests use a replaceable Trash executor.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 420)
        .padding()
    }
}

struct AboutView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DevSpace")
                .font(.title)
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"))")
            Text("See how much space developer tools occupy, which projects own that data, and what can be separated from active builds.")
                .foregroundStyle(.secondary)
            Link("github.com/3tonua/devspace", destination: URL(string: "https://github.com/3tonua/devspace")!)
            Text("MIT License. No accounts, telemetry or background uploads.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 420)
    }
}
