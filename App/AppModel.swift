import AppKit
import DevSpaceCore
import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppModel {
    var isDemo: Bool
    var trashEnabled: Bool
    var openedFixturePath: String?
    var roots: [ScanRoot] = []
    var snapshot: ScanSnapshot
    var selectedID: ArtifactRecord.ID?
    var checkedIDs: Set<ArtifactRecord.ID> = []
    var isScanning = false
    var progress: ScanProgress?
    var statusMessage = "Choose a folder to measure developer artifacts."
    var showReview = false
    var showConfirm = false
    var showAbout = false
    var pendingPlan: TrashPlan?
    var lastResults: [TrashItemResult] = []
    var lastOccupiedBeforeTrash: Int64?
    var pinnedProjectPaths: [String] = []
    var includeStandardDerivedData = false
    var recentMinutes: Double = 30
    var errorMessage: String?

    private var scanTask: Task<Void, Never>?
    private let engine: ScanEngine
    private let planner: TrashPlanner
    private let trashExecutor: TrashExecuting
    private let defaults: UserDefaults
    private let clock: Clock

    init() {
        let options = LaunchOptions.parse()
        self.isDemo = options.isDemo
        self.trashEnabled = options.isDemo
        self.clock = SystemClock()
        self.snapshot = .empty(at: Date())
        if options.isDemo {
            let suite = "com.3tonua.devspace.demo"
            self.defaults = UserDefaults(suiteName: suite) ?? .standard
            self.defaults.removePersistentDomain(forName: suite)
            self.engine = ScanEngine(
                fileSystem: LiveFileSystem(),
                clock: SystemClock(),
                processes: StubProcessInspector()
            )
            self.planner = TrashPlanner(
                fileSystem: LiveFileSystem(),
                clock: SystemClock(),
                processes: StubProcessInspector()
            )
            self.trashExecutor = RefusingTrashExecutor(message: "Demo mode never uses the system Trash")
            self.roots = DemoCatalog.roots
            self.snapshot = DemoCatalog.snapshot(at: Date())
            self.statusMessage = "Demo uses fictional data and temporary storage."
        } else {
            self.engine = ScanEngine()
            self.planner = TrashPlanner()
            // System Trash stays disabled until a person confirms safe behavior.
            self.trashExecutor = RefusingTrashExecutor(
                message: "System Trash is disabled in this candidate"
            )
            if let openPath = options.openPath {
                let suite = "com.3tonua.devspace.fixture"
                self.defaults = UserDefaults(suiteName: suite) ?? .standard
                self.defaults.removePersistentDomain(forName: suite)
                switch LaunchOptions.validatedOpenRoot(openPath) {
                case .success(let root):
                    self.openedFixturePath = root.path
                    self.roots = [root]
                    self.statusMessage = "Scanning temporary fixture. System Trash is disabled."
                case .failure(let error):
                    self.errorMessage = error.message
                    self.statusMessage = error.message
                }
            } else {
                self.defaults = .standard
                loadSettings()
                self.statusMessage = "Choose a folder to measure developer artifacts. System Trash is disabled in this candidate."
            }
        }
        if let launchError = options.errorMessage {
            self.errorMessage = launchError
        }
    }

    var selectedRecord: ArtifactRecord? {
        snapshot.records.first { $0.id == selectedID }
    }

    var checkedRecords: [ArtifactRecord] {
        snapshot.records.filter { checkedIDs.contains($0.id) }
    }

    var checkedAllocated: Int64 {
        checkedRecords.reduce(0) { $0 + $1.size.allocated }
    }

    var configuration: ScanConfiguration {
        var scanRoots = roots
        if includeStandardDerivedData, !isDemo, openedFixturePath == nil {
            for suggested in StandardDirectories.suggested() where !scanRoots.contains(where: { $0.path == suggested.path }) {
                scanRoots.append(suggested)
            }
        }
        return ScanConfiguration(
            roots: scanRoots,
            pinnedProjectPaths: pinnedProjectPaths,
            recentModificationInterval: recentMinutes * 60,
            treatSharedLockAsActivity: true
        )
    }

    func chooseFolder() {
        guard !isDemo, openedFixturePath == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Scan"
        panel.message = "Choose folders DevSpace may measure. Home is never scanned automatically."
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let root = ScanRoot(path: PathSafety.realPath(url.path), kind: .userSelected)
            if !roots.contains(root) {
                roots.append(root)
            }
        }
        persistSettings()
        rescan()
    }

    func addStandardDerivedData() {
        guard !isDemo else { return }
        includeStandardDerivedData = true
        persistSettings()
        rescan()
    }

    func rescan() {
        if isDemo {
            snapshot = DemoCatalog.snapshot(at: clock.now())
            checkedIDs = []
            selectedID = snapshot.records.first?.id
            statusMessage = "Demo scan complete. Data is fictional."
            return
        }
        guard !configuration.roots.isEmpty else {
            statusMessage = "Choose a folder to measure developer artifacts."
            return
        }
        scanTask?.cancel()
        isScanning = true
        errorMessage = nil
        statusMessage = "Scanning…"
        let configuration = configuration
        scanTask = Task { [weak self] in
            guard let self else { return }
            do {
                let snapshot = try await self.engine.scan(configuration: configuration) { progress in
                    Task { @MainActor in
                        self.progress = progress
                    }
                }
                guard !Task.isCancelled else { return }
                self.snapshot = snapshot
                self.checkedIDs = []
                if let selectedID = self.selectedID, !snapshot.records.contains(where: { $0.id == selectedID }) {
                    self.selectedID = snapshot.records.first?.id
                } else if self.selectedID == nil {
                    self.selectedID = snapshot.records.first?.id
                }
                self.isScanning = false
                self.progress = nil
                if snapshot.cancelled {
                    self.statusMessage = "Scan cancelled. Partial results are shown."
                } else {
                    self.statusMessage = "Scan finished. Nothing is selected."
                }
            } catch is CancellationError {
                self.isScanning = false
                self.statusMessage = "Scan cancelled."
            } catch {
                self.isScanning = false
                self.errorMessage = error.localizedDescription
                self.statusMessage = "Scan failed."
            }
        }
    }

    func cancelScan() {
        scanTask?.cancel()
        isScanning = false
        statusMessage = "Scan cancelled."
    }

    func toggleChecked(_ record: ArtifactRecord) {
        guard trashEnabled, record.canSelectForTrash else { return }
        if checkedIDs.contains(record.id) {
            checkedIDs.remove(record.id)
        } else {
            checkedIDs.insert(record.id)
        }
    }

    func reviewSelection() {
        guard trashEnabled, !checkedRecords.isEmpty else { return }
        do {
            if isDemo {
                pendingPlan = TrashPlan(
                    items: checkedRecords.compactMap { record in
                        guard let identity = record.identity else { return nil }
                        return TrashPlanItem(
                            id: record.id,
                            path: record.path,
                            projectName: record.projectName,
                            estimatedAllocated: record.size.allocated,
                            identity: identity,
                            volumeIdentifier: record.volumeIdentifier,
                            lastModified: record.lastModified,
                            allowedRoot: "/Demo"
                        )
                    },
                    createdAt: clock.now()
                )
            } else {
                pendingPlan = try planner.makePlan(
                    selection: checkedRecords,
                    snapshot: snapshot,
                    configuration: configuration
                )
            }
            showReview = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func confirmTrash() {
        guard let plan = pendingPlan else { return }
        lastOccupiedBeforeTrash = snapshot.occupied.allocated
        if isDemo {
            var next = snapshot
            var results: [TrashItemResult] = []
            for item in plan.items {
                next = DemoCatalog.removing(path: item.path, from: next, at: clock.now())
                results.append(
                    TrashItemResult(
                        id: item.id,
                        path: item.path,
                        outcome: .moved,
                        message: "Demo only: the fictional item was removed from this temporary view. No real files were touched."
                    )
                )
            }
            snapshot = next
            lastResults = results
            checkedIDs = []
            showConfirm = false
            showReview = false
            pendingPlan = nil
            statusMessage = "Demo cleanup finished. Rescan uses the fictional catalog remainder."
            return
        }

        lastResults = [
            TrashItemResult(
                id: plan.items.first?.id ?? "trash-disabled",
                path: plan.items.first?.path ?? "",
                outcome: .refused,
                message: "System Trash is disabled in this candidate. Reveal the path in Finder if you need to inspect it."
            ),
        ]
        showConfirm = false
        showReview = false
        pendingPlan = nil
        statusMessage = "System Trash is disabled. No files were moved."
        _ = trashExecutor
    }

    func revealInFinder(_ path: String) {
        guard !isDemo else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func pinSelectedProject() {
        guard let record = selectedRecord else { return }
        let pin = record.projectPath ?? record.path
        if !pinnedProjectPaths.contains(pin) {
            pinnedProjectPaths.append(pin)
            persistSettings()
            if !isDemo { rescan() }
        }
    }

    func persistSettings() {
        guard !isDemo, openedFixturePath == nil else { return }
        defaults.set(roots.map(\.path), forKey: "roots")
        defaults.set(pinnedProjectPaths, forKey: "pinned")
        defaults.set(includeStandardDerivedData, forKey: "includeStandardDerivedData")
        defaults.set(recentMinutes, forKey: "recentMinutes")
    }

    private func loadSettings() {
        let paths = defaults.stringArray(forKey: "roots") ?? []
        roots = paths.map { ScanRoot(path: $0) }
        pinnedProjectPaths = defaults.stringArray(forKey: "pinned") ?? []
        includeStandardDerivedData = defaults.bool(forKey: "includeStandardDerivedData")
        let stored = defaults.double(forKey: "recentMinutes")
        if stored > 0 { recentMinutes = stored }
    }
}
