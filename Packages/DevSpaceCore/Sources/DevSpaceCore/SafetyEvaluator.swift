import Foundation

public struct SafetyContext: Sendable {
    public var now: Date
    public var recentModificationInterval: TimeInterval
    public var pinnedProjectPaths: [String]
    public var runningTools: Set<String>
    public var sharedLockHeld: Bool
    public var treatSharedLockAsActivity: Bool
    public var allowedRoots: [ScanRoot]
    public var competingOperation: Bool

    public init(
        now: Date,
        recentModificationInterval: TimeInterval,
        pinnedProjectPaths: [String],
        runningTools: Set<String>,
        sharedLockHeld: Bool,
        treatSharedLockAsActivity: Bool,
        allowedRoots: [ScanRoot],
        competingOperation: Bool = false
    ) {
        self.now = now
        self.recentModificationInterval = recentModificationInterval
        self.pinnedProjectPaths = pinnedProjectPaths
        self.runningTools = runningTools
        self.sharedLockHeld = sharedLockHeld
        self.treatSharedLockAsActivity = treatSharedLockAsActivity
        self.allowedRoots = allowedRoots
        self.competingOperation = competingOperation
    }
}

public struct SafetyEvaluator: Sendable {
    public var fileSystem: FileSystem

    public init(fileSystem: FileSystem) {
        self.fileSystem = fileSystem
    }

    public func evaluate(
        path: String,
        category: ArtifactCategory,
        projectPath: String?,
        lastModified: Date?,
        size: ByteSize,
        identity: FileIdentity?,
        structureConfirmed: Bool,
        inaccessible: Bool,
        context: SafetyContext
    ) -> (SafetyGroup, [SafetyReason]) {
        var reasons: [SafetyReason] = []

        if identity?.isSymlink == true
            || PathSafety.hasSymlinkComponent(path, underAny: context.allowedRoots.map(\.path), fileSystem: fileSystem)
        {
            reasons.append(.symlink)
            return (.unknown, reasons)
        }
        if !PathSafety.isInsideAny(path, roots: context.allowedRoots.map(\.path)) {
            reasons.append(.outsideAllowedRoot)
            return (.unknown, reasons)
        }
        if context.allowedRoots.contains(where: { PathSafety.standardized($0.path) == PathSafety.standardized(path) }) {
            reasons.append(.ambiguousPath)
            return (.protected, reasons)
        }

        if inaccessible || !size.isComplete {
            reasons.append(inaccessible ? .accessDenied : .incompleteMeasurement)
        }
        if context.competingOperation {
            reasons.append(.competingOperation)
        }

        if isPinned(path: path, projectPath: projectPath, pinned: context.pinnedProjectPaths) {
            reasons.append(.pinnedProject)
        }

        if category.isInformationalOnly {
            reasons.append(.informationalCategory)
            return (.protected, unique(reasons))
        }

        if !category.isTrashEligibleCategory {
            reasons.append(.analysisOnly)
        }

        if category == .xcodeDerivedData && !structureConfirmed {
            reasons.append(.structureUnconfirmed)
        }

        let buildTools: Set<String> = ["xcodebuild", "XCBBuildService", "swift-build", "swift-frontend", "SwiftBuild", "Xcode"]
        if category == .xcodeDerivedData || category == .swiftPMBuild {
            if !context.runningTools.isDisjoint(with: buildTools) {
                reasons.append(.activeBuild)
            }
            if context.treatSharedLockAsActivity && context.sharedLockHeld {
                reasons.append(.sharedBuildLock)
            }
            if context.runningTools.contains("Xcode") {
                reasons.append(.openProject)
            }
        }

        if let lastModified, context.now.timeIntervalSince(lastModified) < context.recentModificationInterval {
            reasons.append(.recentlyModified)
        }

        if lastModified == nil {
            reasons.append(.activityUnknown)
        }

        if !fileSystem.isReadable(at: URL(fileURLWithPath: path)) {
            reasons.append(.lockedPath)
        }

        let blocking: Set<SafetyReason> = [
            .accessDenied, .incompleteMeasurement, .activityUnknown, .lockedPath,
            .structureUnconfirmed, .ambiguousPath, .symlink, .outsideAllowedRoot,
        ]
        if reasons.contains(where: { blocking.contains($0) }) {
            return (.unknown, unique(reasons))
        }

        let protecting: Set<SafetyReason> = [
            .analysisOnly, .informationalCategory, .activeBuild, .sharedBuildLock,
            .recentlyModified, .pinnedProject, .openProject, .competingOperation,
        ]
        if reasons.contains(where: { protecting.contains($0) }) {
            return (.protected, unique(reasons))
        }

        if category.isTrashEligibleCategory && structureConfirmed {
            return (.availableForReview, unique(reasons))
        }

        reasons.append(.analysisOnly)
        return (.protected, unique(reasons))
    }

    private func isPinned(path: String, projectPath: String?, pinned: [String]) -> Bool {
        pinned.contains { pin in
            PathSafety.isInside(path, root: pin)
                || (projectPath.map { PathSafety.isInside($0, root: pin) || PathSafety.standardized($0) == PathSafety.standardized(pin) } ?? false)
                || PathSafety.standardized(path) == PathSafety.standardized(pin)
        }
    }

    private func unique(_ reasons: [SafetyReason]) -> [SafetyReason] {
        var seen: Set<SafetyReason> = []
        return reasons.filter { seen.insert($0).inserted }
    }
}
