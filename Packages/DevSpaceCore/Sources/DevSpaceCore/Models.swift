import Foundation

public enum ArtifactCategory: String, Sendable, Codable, CaseIterable, Identifiable {
    case xcodeDerivedData
    case swiftPMBuild
    case nodeModules
    case simulatorData
    case xcodeArchives
    case androidSDK
    case gradle
    case docker
    case gitWorktree
    case other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .xcodeDerivedData: "Xcode DerivedData"
        case .swiftPMBuild: "SwiftPM .build"
        case .nodeModules: "node_modules"
        case .simulatorData: "Simulator data"
        case .xcodeArchives: "Xcode archives"
        case .androidSDK: "Android SDK"
        case .gradle: "Gradle"
        case .docker: "Docker"
        case .gitWorktree: "Git worktree"
        case .other: "Other"
        }
    }

    /// v1 may offer Trash only for recognized per-project Xcode DerivedData.
    public var isTrashEligibleCategory: Bool {
        self == .xcodeDerivedData
    }

    public var isInformationalOnly: Bool {
        switch self {
        case .simulatorData, .xcodeArchives, .androidSDK, .gradle, .docker, .gitWorktree:
            true
        default:
            false
        }
    }
}

public enum SafetyGroup: String, Sendable, Codable, CaseIterable, Identifiable {
    case availableForReview
    case protected
    case unknown

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .availableForReview: "Available for Review"
        case .protected: "Protected"
        case .unknown: "Unknown"
        }
    }
}

public enum SafetyReason: String, Sendable, Codable, CaseIterable {
    case analysisOnly
    case informationalCategory
    case activeBuild
    case sharedBuildLock
    case recentlyModified
    case pinnedProject
    case openProject
    case ambiguousPath
    case accessDenied
    case activityUnknown
    case incompleteMeasurement
    case symlink
    case outsideAllowedRoot
    case structureUnconfirmed
    case lockedPath
    case competingOperation
    case cloudPlaceholder
    case volumeBoundary

    public var displayName: String {
        switch self {
        case .analysisOnly: "Measured only; Trash is limited to inactive Xcode DerivedData"
        case .informationalCategory: "Informational category; never offered for cleanup"
        case .activeBuild: "A developer tool that can write this path is running"
        case .sharedBuildLock: "The shared Mac build lock is held"
        case .recentlyModified: "Modified recently; last-modified is not last use"
        case .pinnedProject: "Pinned as a protected project"
        case .openProject: "A matching project appears to be open"
        case .ambiguousPath: "Project correspondence is ambiguous"
        case .accessDenied: "Some contents could not be read"
        case .activityUnknown: "Activity could not be ruled out"
        case .incompleteMeasurement: "Size is incomplete because parts were inaccessible"
        case .symlink: "Path is a symbolic link"
        case .outsideAllowedRoot: "Path is outside the allowed roots"
        case .structureUnconfirmed: "DerivedData structure was not confirmed"
        case .lockedPath: "Path could not be inspected safely"
        case .competingOperation: "Another scan or cleanup is in progress"
        case .cloudPlaceholder: "Cloud item is not fully local; download was not requested"
        case .volumeBoundary: "Skipped because it sits on another volume"
        }
    }
}

public struct ByteSize: Hashable, Sendable, Codable {
    public var allocated: Int64
    public var logical: Int64
    public var isComplete: Bool

    public init(allocated: Int64, logical: Int64, isComplete: Bool = true) {
        self.allocated = allocated
        self.logical = logical
        self.isComplete = isComplete
    }

    public static let zero = ByteSize(allocated: 0, logical: 0)

    public static func + (lhs: ByteSize, rhs: ByteSize) -> ByteSize {
        ByteSize(
            allocated: lhs.allocated + rhs.allocated,
            logical: lhs.logical + rhs.logical,
            isComplete: lhs.isComplete && rhs.isComplete
        )
    }
}

public struct FileIdentity: Hashable, Sendable, Codable {
    public var device: UInt64
    public var inode: UInt64
    public var isDirectory: Bool
    public var isSymlink: Bool
    public var isRegularFile: Bool

    public init(
        device: UInt64,
        inode: UInt64,
        isDirectory: Bool,
        isSymlink: Bool,
        isRegularFile: Bool
    ) {
        self.device = device
        self.inode = inode
        self.isDirectory = isDirectory
        self.isSymlink = isSymlink
        self.isRegularFile = isRegularFile
    }
}

public struct ScanRoot: Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var path: String
    public var kind: Kind

    public enum Kind: String, Sendable, Codable {
        case userSelected
        case standardDerivedData
    }

    public init(path: String, kind: Kind = .userSelected) {
        self.path = path
        self.kind = kind
        self.id = path
    }

    public var url: URL { URL(fileURLWithPath: path, isDirectory: true) }
}

public struct ArtifactRecord: Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var path: String
    public var projectName: String
    public var projectPath: String?
    public var detectionSource: String
    public var category: ArtifactCategory
    public var size: ByteSize
    public var lastModified: Date?
    public var identity: FileIdentity?
    public var volumeIdentifier: String?
    public var group: SafetyGroup
    public var reasons: [SafetyReason]
    public var structureConfirmed: Bool

    public init(
        id: String,
        path: String,
        projectName: String,
        projectPath: String? = nil,
        detectionSource: String,
        category: ArtifactCategory,
        size: ByteSize,
        lastModified: Date?,
        identity: FileIdentity?,
        volumeIdentifier: String?,
        group: SafetyGroup,
        reasons: [SafetyReason],
        structureConfirmed: Bool
    ) {
        self.id = id
        self.path = path
        self.projectName = projectName
        self.projectPath = projectPath
        self.detectionSource = detectionSource
        self.category = category
        self.size = size
        self.lastModified = lastModified
        self.identity = identity
        self.volumeIdentifier = volumeIdentifier
        self.group = group
        self.reasons = reasons
        self.structureConfirmed = structureConfirmed
    }

    public var url: URL { URL(fileURLWithPath: path) }

    public var canSelectForTrash: Bool {
        group == .availableForReview && category.isTrashEligibleCategory && structureConfirmed
    }
}

public struct ScanProgress: Hashable, Sendable {
    public var visitedCount: Int
    public var currentPath: String
    public var foundCount: Int

    public init(visitedCount: Int, currentPath: String, foundCount: Int) {
        self.visitedCount = visitedCount
        self.currentPath = currentPath
        self.foundCount = foundCount
    }
}

public struct ScanSnapshot: Hashable, Sendable {
    public var roots: [ScanRoot]
    public var records: [ArtifactRecord]
    public var occupied: ByteSize
    public var availableToMove: ByteSize
    public var unknownBytesHint: Bool
    public var scannedAt: Date
    public var cancelled: Bool
    public var notes: [String]

    public init(
        roots: [ScanRoot],
        records: [ArtifactRecord],
        occupied: ByteSize,
        availableToMove: ByteSize,
        unknownBytesHint: Bool,
        scannedAt: Date,
        cancelled: Bool,
        notes: [String]
    ) {
        self.roots = roots
        self.records = records
        self.occupied = occupied
        self.availableToMove = availableToMove
        self.unknownBytesHint = unknownBytesHint
        self.scannedAt = scannedAt
        self.cancelled = cancelled
        self.notes = notes
    }

    public static func empty(at date: Date) -> ScanSnapshot {
        ScanSnapshot(
            roots: [],
            records: [],
            occupied: .zero,
            availableToMove: .zero,
            unknownBytesHint: false,
            scannedAt: date,
            cancelled: false,
            notes: []
        )
    }

    public func records(in group: SafetyGroup) -> [ArtifactRecord] {
        records.filter { $0.group == group }
    }
}

public struct ScanConfiguration: Hashable, Sendable {
    public var roots: [ScanRoot]
    public var pinnedProjectPaths: [String]
    public var recentModificationInterval: TimeInterval
    public var treatSharedLockAsActivity: Bool

    public init(
        roots: [ScanRoot],
        pinnedProjectPaths: [String] = [],
        recentModificationInterval: TimeInterval = 30 * 60,
        treatSharedLockAsActivity: Bool = true
    ) {
        self.roots = roots
        self.pinnedProjectPaths = pinnedProjectPaths
        self.recentModificationInterval = recentModificationInterval
        self.treatSharedLockAsActivity = treatSharedLockAsActivity
    }
}

public struct TrashPlanItem: Hashable, Sendable, Identifiable {
    public var id: String
    public var path: String
    public var projectName: String
    public var estimatedAllocated: Int64
    public var identity: FileIdentity
    public var volumeIdentifier: String?
    public var lastModified: Date?
    public var allowedRoot: String

    public init(
        id: String,
        path: String,
        projectName: String,
        estimatedAllocated: Int64,
        identity: FileIdentity,
        volumeIdentifier: String?,
        lastModified: Date?,
        allowedRoot: String
    ) {
        self.id = id
        self.path = path
        self.projectName = projectName
        self.estimatedAllocated = estimatedAllocated
        self.identity = identity
        self.volumeIdentifier = volumeIdentifier
        self.lastModified = lastModified
        self.allowedRoot = allowedRoot
    }
}

public struct TrashPlan: Hashable, Sendable {
    public var items: [TrashPlanItem]
    public var createdAt: Date
    public var estimatedAllocated: Int64

    public init(items: [TrashPlanItem], createdAt: Date) {
        self.items = items
        self.createdAt = createdAt
        self.estimatedAllocated = items.reduce(0) { $0 + $1.estimatedAllocated }
    }
}

public enum TrashItemOutcome: String, Sendable, Codable {
    case moved
    case refused
    case failed
}

public struct TrashItemResult: Hashable, Sendable, Identifiable {
    public var id: String
    public var path: String
    public var outcome: TrashItemOutcome
    public var message: String

    public init(id: String, path: String, outcome: TrashItemOutcome, message: String) {
        self.id = id
        self.path = path
        self.outcome = outcome
        self.message = message
    }
}

public struct TrashBatchResult: Hashable, Sendable {
    public var results: [TrashItemResult]
    public var shouldRescan: Bool

    public init(results: [TrashItemResult], shouldRescan: Bool) {
        self.results = results
        self.shouldRescan = shouldRescan
    }
}

public enum DevSpaceError: Error, Sendable, Equatable {
    case cancelled
    case noRoots
    case emptySelection
    case ineligibleSelection
    case planRejected(String)
}
