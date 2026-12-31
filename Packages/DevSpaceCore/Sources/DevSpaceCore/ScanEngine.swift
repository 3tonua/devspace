import Foundation

public actor ScanEngine {
    private let fileSystem: FileSystem
    private let clock: Clock
    private let processes: ProcessInspecting
    private let recognizer: ArtifactRecognizer
    private let measurer: DirectoryMeasurer
    private let safety: SafetyEvaluator

    public init(
        fileSystem: FileSystem = LiveFileSystem(),
        clock: Clock = SystemClock(),
        processes: ProcessInspecting = LiveProcessInspector()
    ) {
        self.fileSystem = fileSystem
        self.clock = clock
        self.processes = processes
        self.recognizer = ArtifactRecognizer(fileSystem: fileSystem)
        self.measurer = DirectoryMeasurer(fileSystem: fileSystem)
        self.safety = SafetyEvaluator(fileSystem: fileSystem)
    }

    public func scan(
        configuration: ScanConfiguration,
        progress: (@Sendable (ScanProgress) -> Void)? = nil
    ) async throws -> ScanSnapshot {
        guard !configuration.roots.isEmpty else { throw DevSpaceError.noRoots }

        var visited = 0
        var records: [ArtifactRecord] = []
        var notes: [String] = [
            "Allocated size is disk occupancy. Logical size is the sum of file lengths.",
            "APFS clones and Trash do not guarantee immediate free space.",
            "Last modified is not last use.",
        ]
        var seenInodes: Set<FileIdentity> = []
        var cancelled = false
        let allowed = configuration.roots.map {
            ScanRoot(path: PathSafety.realPath($0.path), kind: $0.kind)
        }

        let context = SafetyContext(
            now: clock.now(),
            recentModificationInterval: configuration.recentModificationInterval,
            pinnedProjectPaths: configuration.pinnedProjectPaths,
            runningTools: processes.runningToolNames(),
            sharedLockHeld: processes.isSharedBuildLockHeld(),
            treatSharedLockAsActivity: configuration.treatSharedLockAsActivity,
            allowedRoots: allowed
        )

        func report(_ path: String) {
            progress?(ScanProgress(visitedCount: visited, currentPath: path, foundCount: records.count))
        }

        do {
            for root in allowed {
                try Task.checkCancellation()
                let rootURL = root.url
                guard fileSystem.fileExists(at: rootURL) else {
                    notes.append("Root is missing: \(root.path)")
                    continue
                }
                if PathSafety.rootIsSymlink(root.path, fileSystem: fileSystem) {
                    notes.append("Skipped root because it is a symbolic link: \(root.path)")
                    continue
                }
                let volume = try? fileSystem.volumeIdentifier(at: rootURL)
                try walk(
                    url: rootURL,
                    parent: nil,
                    root: root,
                    volume: volume,
                    configuration: configuration,
                    context: context,
                    seenInodes: &seenInodes,
                    records: &records,
                    visited: &visited,
                    report: report
                )
            }
        } catch is CancellationError {
            cancelled = true
        } catch DevSpaceError.cancelled {
            cancelled = true
        }

        records.sort {
            if $0.group != $1.group {
                return groupOrder($0.group) < groupOrder($1.group)
            }
            if $0.size.allocated != $1.size.allocated {
                return $0.size.allocated > $1.size.allocated
            }
            return $0.path < $1.path
        }

        let occupied = records.reduce(ByteSize.zero) { $0 + $1.size }
        let available = records
            .filter(\.canSelectForTrash)
            .reduce(ByteSize.zero) { $0 + $1.size }
        let unknown = records.contains { !$0.size.isComplete || $0.group == .unknown }

        return ScanSnapshot(
            roots: allowed,
            records: records,
            occupied: occupied,
            availableToMove: available,
            unknownBytesHint: unknown,
            scannedAt: clock.now(),
            cancelled: cancelled,
            notes: notes
        )
    }

    private func walk(
        url: URL,
        parent: URL?,
        root: ScanRoot,
        volume: String?,
        configuration: ScanConfiguration,
        context: SafetyContext,
        seenInodes: inout Set<FileIdentity>,
        records: inout [ArtifactRecord],
        visited: inout Int,
        report: (String) -> Void
    ) throws {
        try Task.checkCancellation()
        visited += 1
        report(url.path)

        let entry: DirectoryEntry
        do {
            entry = try fileSystem.entry(at: url)
        } catch FileSystemError.accessDenied {
            records.append(
                unknownRecord(
                    path: url.path,
                    reason: .accessDenied,
                    context: context
                )
            )
            return
        } catch {
            return
        }

        if entry.identity.isSymlink {
            return
        }
        if let volume, let other = entry.volumeIdentifier, other != volume {
            return
        }
        if entry.isUbiquitous && !entry.isDownloaded {
            records.append(
                unknownRecord(
                    path: url.path,
                    reason: .cloudPlaceholder,
                    context: context
                )
            )
            return
        }
        guard entry.identity.isDirectory else { return }

        if url.lastPathComponent == ".git" {
            return
        }

        if let recognition = recognizer.recognize(directory: url, parent: parent) {
            if recognition.category == .gitWorktree {
                // Informational only: measure nothing extra here; continue walking the worktree
                // so nested .build / node_modules can still be found, but record the worktree itself
                // without claiming its sources as reclaimable space.
                records.append(
                    makeRecord(
                        url: url,
                        recognition: recognition,
                        size: ByteSize(allocated: 0, logical: 0, isComplete: true),
                        lastModified: entry.modified,
                        identity: entry.identity,
                        volume: entry.volumeIdentifier,
                        inaccessible: false,
                        context: context
                    )
                )
            } else {
                var localSeen = seenInodes
                let measurement = try measurer.measure(
                    url,
                    volumeIdentifier: volume,
                    seenInodes: &localSeen,
                    isCancelled: { Task.isCancelled }
                )
                seenInodes = localSeen
                records.append(
                    makeRecord(
                        url: url,
                        recognition: recognition,
                        size: measurement.size,
                        lastModified: measurement.lastModified ?? entry.modified,
                        identity: entry.identity,
                        volume: entry.volumeIdentifier,
                        inaccessible: measurement.inaccessibleCount > 0,
                        context: context
                    )
                )
                return
            }
        }

        let children: [DirectoryEntry]
        do {
            children = try fileSystem.contents(of: url)
        } catch FileSystemError.accessDenied {
            records.append(
                unknownRecord(path: url.path, reason: .accessDenied, context: context)
            )
            return
        }

        for child in children.sorted(by: { $0.name < $1.name }) {
            try walk(
                url: child.url,
                parent: url,
                root: root,
                volume: volume,
                configuration: configuration,
                context: context,
                seenInodes: &seenInodes,
                records: &records,
                visited: &visited,
                report: report
            )
        }
    }

    private func makeRecord(
        url: URL,
        recognition: Recognition,
        size: ByteSize,
        lastModified: Date?,
        identity: FileIdentity,
        volume: String?,
        inaccessible: Bool,
        context: SafetyContext
    ) -> ArtifactRecord {
        let evaluated = safety.evaluate(
            path: url.path,
            category: recognition.category,
            projectPath: recognition.projectPath,
            lastModified: lastModified,
            size: size,
            identity: identity,
            structureConfirmed: recognition.structureConfirmed,
            inaccessible: inaccessible,
            context: context
        )
        return ArtifactRecord(
            id: url.path,
            path: url.path,
            projectName: recognition.projectName,
            projectPath: recognition.projectPath,
            detectionSource: recognition.detectionSource,
            category: recognition.category,
            size: size,
            lastModified: lastModified,
            identity: identity,
            volumeIdentifier: volume,
            group: evaluated.0,
            reasons: evaluated.1,
            structureConfirmed: recognition.structureConfirmed
        )
    }

    private func unknownRecord(path: String, reason: SafetyReason, context: SafetyContext) -> ArtifactRecord {
        ArtifactRecord(
            id: path,
            path: path,
            projectName: URL(fileURLWithPath: path).lastPathComponent,
            projectPath: nil,
            detectionSource: "Filesystem inspection",
            category: .other,
            size: ByteSize(allocated: 0, logical: 0, isComplete: false),
            lastModified: nil,
            identity: try? fileSystem.identity(at: URL(fileURLWithPath: path)),
            volumeIdentifier: nil,
            group: .unknown,
            reasons: [reason],
            structureConfirmed: false
        )
    }

    private func groupOrder(_ group: SafetyGroup) -> Int {
        switch group {
        case .availableForReview: 0
        case .protected: 1
        case .unknown: 2
        }
    }
}
