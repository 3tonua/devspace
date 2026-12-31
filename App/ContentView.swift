import DevSpaceCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            VStack(spacing: 0) {
                header
                Divider()
                HSplitView {
                    table
                    inspector
                        .frame(minWidth: 260, idealWidth: 300, maxWidth: 360)
                }
                Divider()
                footer
            }
        }
        .navigationTitle(model.isDemo ? "DevSpace Demo" : "DevSpace")
        .toolbar {
            ToolbarItemGroup {
                if model.isDemo {
                    Text("Demo")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.yellow.opacity(0.35), in: Capsule())
                        .accessibilityLabel("Demo mode")
                }
                Button("Choose Folder…") { model.chooseFolder() }
                    .disabled(model.isDemo || model.openedFixturePath != nil)
                Button("Rescan") { model.rescan() }
                    .disabled(model.roots.isEmpty && !model.isDemo)
                if model.isScanning {
                    Button("Cancel") { model.cancelScan() }
                }
            }
        }
        .sheet(isPresented: $model.showReview) {
            ReviewSheet(model: model)
        }
        .sheet(isPresented: $model.showConfirm) {
            ConfirmSheet(model: model)
        }
        .sheet(isPresented: $model.showAbout) {
            AboutView()
        }
        .alert("DevSpace", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onAppear {
            if model.snapshot.records.isEmpty && (!model.roots.isEmpty || model.isDemo) {
                model.rescan()
            }
        }
    }

    private var sidebar: some View {
        List {
            Section("Roots") {
                if model.roots.isEmpty && !model.isDemo {
                    Text("No folder selected")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.roots) { root in
                    Text(root.path)
                        .lineLimit(2)
                        .help(root.path)
                }
            }
            Section("Groups") {
                ForEach(SafetyGroup.allCases) { group in
                    HStack {
                        Text(group.displayName)
                        Spacer()
                        Text("\(model.snapshot.records(in: group).count)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 220)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Occupied")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(ByteFormatting.disk(model.snapshot.occupied.allocated))
                        .font(.title2.monospacedDigit())
                    Text("Logical \(ByteFormatting.disk(model.snapshot.occupied.logical))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Available to move")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(ByteFormatting.disk(model.snapshot.availableToMove.allocated))
                        .font(.title2.monospacedDigit())
                    Text("Inactive Xcode DerivedData only")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if model.snapshot.unknownBytesHint {
                    Label("Some sizes are unknown", systemImage: "questionmark.circle")
                        .foregroundStyle(.secondary)
                }
            }
            CategoryBar(records: model.snapshot.records)
            if let progress = model.progress, model.isScanning {
                ProgressView {
                    Text("Visited \(progress.visitedCount) · \(progress.currentPath)")
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            if !model.trashEnabled {
                Text("System Trash is disabled in this candidate. Analysis, protection reasons and Reveal in Finder remain available.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(model.statusMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
            if !model.lastResults.isEmpty {
                ForEach(model.lastResults) { result in
                    Text("\(result.outcome.rawValue): \(result.path) — \(result.message)")
                        .font(.caption)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(12)
    }

    private var table: some View {
        Table(model.snapshot.records, selection: $model.selectedID) {
            TableColumn("") { record in
                Toggle("", isOn: Binding(
                    get: { model.checkedIDs.contains(record.id) },
                    set: { _ in model.toggleChecked(record) }
                ))
                .toggleStyle(.checkbox)
                .disabled(!model.trashEnabled || !record.canSelectForTrash)
                .labelsHidden()
                .accessibilityLabel("Select \(record.projectName)")
            }
            .width(model.trashEnabled ? 28 : 0)
            TableColumn("Project") { record in
                Text(record.projectName)
            }
            TableColumn("Category") { record in
                Text(record.category.displayName)
            }
            TableColumn("Allocated") { record in
                Text(record.size.isComplete ? ByteFormatting.disk(record.size.allocated) : "Unknown")
                    .monospacedDigit()
            }
            TableColumn("Last modified") { record in
                if let date = record.lastModified {
                    Text(date, format: .dateTime.year().month().day().hour().minute())
                } else {
                    Text("Unknown")
                        .foregroundStyle(.secondary)
                }
            }
            TableColumn("Safety") { record in
                Text(record.group.displayName)
            }
        }
        .tableStyle(.inset)
    }

    private var inspector: some View {
        Group {
            if let record = model.selectedRecord {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(record.projectName)
                            .font(.headline)
                        labeled("Path", record.path)
                        labeled("Detection", record.detectionSource)
                        labeled("Allocated", ByteFormatting.allocatedAndLogical(record.size))
                        labeled("Safety", record.group.displayName)
                        if record.reasons.isEmpty {
                            labeled("Status reason", "Inactive recognized DerivedData inside an allowed root")
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Status reason")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                ForEach(record.reasons, id: \.self) { reason in
                                    Text(reason.displayName)
                                }
                            }
                        }
                        Button("Reveal in Finder") {
                            model.revealInFinder(record.path)
                        }
                        .disabled(model.isDemo)
                        Button("Pin as Protected") {
                            model.pinSelectedProject()
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ContentUnavailableView("No selection", systemImage: "internaldrive", description: Text("Select a row to inspect its path and protection reason."))
            }
        }
        .background(.background)
    }

    private var footer: some View {
        HStack {
            Text("\(model.checkedRecords.count) selected · \(ByteFormatting.disk(model.checkedAllocated))")
                .monospacedDigit()
            Spacer()
            if let before = model.lastOccupiedBeforeTrash {
                let delta = before - model.snapshot.occupied.allocated
                Text("Measured change \(ByteFormatting.disk(delta))")
                    .foregroundStyle(.secondary)
            }
            if model.trashEnabled {
                Button("Review Selection") {
                    model.reviewSelection()
                }
                .disabled(model.checkedRecords.isEmpty)
                .keyboardShortcut(.defaultAction)
            } else {
                Text("Cleanup disabled")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .textSelection(.enabled)
        }
    }
}

struct CategoryBar: View {
    var records: [ArtifactRecord]

    var body: some View {
        let totals = Dictionary(grouping: records, by: \.category)
            .mapValues { $0.reduce(Int64(0)) { $0 + $1.size.allocated } }
            .filter { $0.value > 0 }
            .sorted { $0.value > $1.value }
        let sum = max(totals.reduce(Int64(0)) { $0 + $1.value }, 1)
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                HStack(spacing: 1) {
                    ForEach(totals, id: \.key) { item in
                        Rectangle()
                            .fill(color(for: item.key))
                            .frame(width: max(2, geo.size.width * CGFloat(item.value) / CGFloat(sum)))
                            .help("\(item.key.displayName): \(ByteFormatting.disk(item.value))")
                    }
                }
            }
            .frame(height: 10)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            HStack(spacing: 12) {
                ForEach(totals.prefix(6), id: \.key) { item in
                    HStack(spacing: 4) {
                        Circle().fill(color(for: item.key)).frame(width: 7, height: 7)
                        Text(item.key.displayName)
                            .font(.caption2)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Category breakdown")
    }

    private func color(for category: ArtifactCategory) -> Color {
        switch category {
        case .xcodeDerivedData: .blue
        case .swiftPMBuild: .teal
        case .nodeModules: .green
        case .simulatorData: .orange
        case .xcodeArchives: .purple
        case .androidSDK: .mint
        case .gradle: .brown
        case .docker: .indigo
        case .gitWorktree: .gray
        case .other: .secondary
        }
    }
}

struct ReviewSheet: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Review Selection")
                .font(.title2)
            Text("\(model.pendingPlan?.items.count ?? 0) object(s) · \(ByteFormatting.disk(model.pendingPlan?.estimatedAllocated ?? 0)) estimated allocated")
            Text("Only recognized inactive per-project Xcode DerivedData can move to Trash. Other categories stay analysis only.")
                .foregroundStyle(.secondary)
            List(model.pendingPlan?.items ?? []) { item in
                VStack(alignment: .leading) {
                    Text(item.projectName)
                    Text(item.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            HStack {
                Button("Cancel") {
                    model.showReview = false
                    model.pendingPlan = nil
                }
                Spacer()
                Button("Continue") {
                    model.showReview = false
                    model.showConfirm = true
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560, height: 380)
    }
}

struct ConfirmSheet: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Move to Trash?")
                .font(.title2)
            Text("DevSpace will recheck each path, then use the system Trash. It will not delete files physically, empty Trash, or stop builds.")
                .foregroundStyle(.secondary)
            List(model.pendingPlan?.items ?? []) { item in
                Text(item.path)
                    .textSelection(.enabled)
            }
            if model.isDemo {
                Text("Demo mode will only update fictional data.")
                    .font(.caption)
            }
            HStack {
                Button("Cancel") {
                    model.showConfirm = false
                    model.pendingPlan = nil
                }
                Spacer()
                Button("Move to Trash") {
                    model.confirmTrash()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560, height: 360)
    }
}
