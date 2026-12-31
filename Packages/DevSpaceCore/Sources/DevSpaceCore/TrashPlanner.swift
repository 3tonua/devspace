import Foundation

public struct TrashPlanner: Sendable {
    public var fileSystem: FileSystem
    public var clock: Clock
    public var processes: ProcessInspecting
    public var recognizer: ArtifactRecognizer
    public var safety: SafetyEvaluator

    public init(
        fileSystem: FileSystem = LiveFileSystem(),
        clock: Clock = SystemClock(),
        processes: ProcessInspecting = LiveProcessInspector()
    ) {
        self.fileSystem = fileSystem
        self.clock = clock
        self.processes = processes
        self.recognizer = ArtifactRecognizer(fileSystem: fileSystem)
        self.safety = SafetyEvaluator(fileSystem: fileSystem)
    }

    public func makePlan(
        selection: [ArtifactRecord],
        snapshot: ScanSnapshot,
        configuration: ScanConfiguration
    ) throws -> TrashPlan {
        guard !selection.isEmpty else { throw DevSpaceError.emptySelection }
        var items: [TrashPlanItem] = []
        for record in selection {
            guard record.canSelectForTrash else {
                throw DevSpaceError.ineligibleSelection
            }
            guard let identity = record.identity else {
                throw DevSpaceError.planRejected("Missing file identity for \(record.path)")
            }
            guard let root = PathSafety.matchingRoot(for: record.path, roots: snapshot.roots) else {
                throw DevSpaceError.planRejected("Path is outside the scanned roots")
            }
            if PathSafety.standardized(record.path) == PathSafety.standardized(root.path) {
                throw DevSpaceError.planRejected("Refusing to trash a whole scan root")
            }
            try revalidate(
                path: record.path,
                expectedIdentity: identity,
                expectedVolume: record.volumeIdentifier,
                expectedModified: record.lastModified,
                allowedRoot: root.path,
                configuration: configuration
            )
            items.append(
                TrashPlanItem(
                    id: record.id,
                    path: record.path,
                    projectName: record.projectName,
                    estimatedAllocated: record.size.allocated,
                    identity: identity,
                    volumeIdentifier: record.volumeIdentifier,
                    lastModified: record.lastModified,
                    allowedRoot: root.path
                )
            )
        }
        return TrashPlan(items: items, createdAt: clock.now())
    }

    public func execute(
        plan: TrashPlan,
        configuration: ScanConfiguration,
        executor: TrashExecuting
    ) -> TrashBatchResult {
        var results: [TrashItemResult] = []
        var shouldRescan = false
        for item in plan.items {
            do {
                try revalidate(
                    path: item.path,
                    expectedIdentity: item.identity,
                    expectedVolume: item.volumeIdentifier,
                    expectedModified: item.lastModified,
                    allowedRoot: item.allowedRoot,
                    configuration: configuration
                )
                try executor.moveToTrash(URL(fileURLWithPath: item.path, isDirectory: true))
                results.append(
                    TrashItemResult(
                        id: item.id,
                        path: item.path,
                        outcome: .moved,
                        message: "Moved to Trash. Restore it from Trash if this was a mistake. Free space may not increase until Trash is emptied."
                    )
                )
                shouldRescan = true
            } catch let error as DevSpaceError {
                shouldRescan = true
                results.append(
                    TrashItemResult(
                        id: item.id,
                        path: item.path,
                        outcome: .refused,
                        message: refusalMessage(error)
                    )
                )
            } catch {
                shouldRescan = true
                results.append(
                    TrashItemResult(
                        id: item.id,
                        path: item.path,
                        outcome: .failed,
                        message: "Trash failed: \(error.localizedDescription)"
                    )
                )
            }
        }
        return TrashBatchResult(results: results, shouldRescan: shouldRescan)
    }

    public func revalidate(
        path: String,
        expectedIdentity: FileIdentity,
        expectedVolume: String?,
        expectedModified: Date?,
        allowedRoot: String,
        configuration: ScanConfiguration
    ) throws {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        if PathSafety.hasSymlinkComponent(path, under: allowedRoot, fileSystem: fileSystem) {
            throw DevSpaceError.planRejected("A path component is a symbolic link")
        }
        if !PathSafety.isInside(path, root: allowedRoot) {
            throw DevSpaceError.planRejected("Path left the allowed root")
        }
        if PathSafety.standardized(path) == PathSafety.standardized(allowedRoot) {
            throw DevSpaceError.planRejected("Refusing to trash a whole scan root")
        }
        guard fileSystem.fileExists(at: url) else {
            throw DevSpaceError.planRejected("Path no longer exists")
        }
        let identity = try fileSystem.identity(at: url)
        if identity.isSymlink || !identity.isDirectory {
            throw DevSpaceError.planRejected("Path is no longer a directory")
        }
        if identity.device != expectedIdentity.device || identity.inode != expectedIdentity.inode {
            throw DevSpaceError.planRejected("File identity changed; the directory may have been replaced")
        }
        if let expectedVolume {
            let currentVolume = try fileSystem.volumeIdentifier(at: url)
            if currentVolume != expectedVolume {
                throw DevSpaceError.planRejected("Volume changed")
            }
        }
        let parent = url.deletingLastPathComponent()
        guard recognizer.confirmDerivedDataStructure(url) else {
            throw DevSpaceError.planRejected("DerivedData structure is no longer confirmed")
        }
        guard let recognition = recognizer.recognize(directory: url, parent: parent),
              recognition.category == .xcodeDerivedData,
              recognition.structureConfirmed
        else {
            throw DevSpaceError.planRejected("Path is no longer recognized as per-project DerivedData")
        }

        let entry = try fileSystem.entry(at: url)
        if let expectedModified, let current = entry.modified, current > expectedModified.addingTimeInterval(1) {
            throw DevSpaceError.planRejected("Path was modified after selection")
        }

        let context = SafetyContext(
            now: clock.now(),
            recentModificationInterval: configuration.recentModificationInterval,
            pinnedProjectPaths: configuration.pinnedProjectPaths,
            runningTools: processes.runningToolNames(),
            sharedLockHeld: processes.isSharedBuildLockHeld(),
            treatSharedLockAsActivity: configuration.treatSharedLockAsActivity,
            allowedRoots: configuration.roots
        )
        let evaluated = safety.evaluate(
            path: path,
            category: .xcodeDerivedData,
            projectPath: recognition.projectPath,
            lastModified: entry.modified,
            size: ByteSize(allocated: entry.allocated, logical: entry.logical),
            identity: identity,
            structureConfirmed: true,
            inaccessible: false,
            context: context
        )
        if evaluated.0 != .availableForReview {
            throw DevSpaceError.planRejected(evaluated.1.map(\.displayName).joined(separator: "; "))
        }
    }

    private func refusalMessage(_ error: DevSpaceError) -> String {
        switch error {
        case .planRejected(let reason):
            "Refused: \(reason). Rescan before trying again."
        default:
            "Refused. Rescan before trying again."
        }
    }
}
