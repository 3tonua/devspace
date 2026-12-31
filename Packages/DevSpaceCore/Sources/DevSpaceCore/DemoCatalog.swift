import Foundation

public enum DemoCatalog: Sendable {
    public static let roots: [ScanRoot] = [
        ScanRoot(path: "/Demo/Projects", kind: .userSelected),
        ScanRoot(path: "/Demo/Library/Developer/Xcode/DerivedData", kind: .standardDerivedData),
    ]

    public static func snapshot(at date: Date) -> ScanSnapshot {
        let records = records(at: date)
        let occupied = records.reduce(ByteSize.zero) { $0 + $1.size }
        let available = records.filter(\.canSelectForTrash).reduce(ByteSize.zero) { $0 + $1.size }
        return ScanSnapshot(
            roots: roots,
            records: records,
            occupied: occupied,
            availableToMove: available,
            unknownBytesHint: true,
            scannedAt: date,
            cancelled: false,
            notes: [
                "Demo data is fictional and stays in temporary storage.",
                "Allocated size is disk occupancy. Logical size is the sum of file lengths.",
                "APFS clones and Trash do not guarantee immediate free space.",
                "Last modified is not last use.",
            ]
        )
    }

    public static func records(at date: Date) -> [ArtifactRecord] {
        let hour: TimeInterval = 3600
        return [
            ArtifactRecord(
                id: "/Demo/Library/Developer/Xcode/DerivedData/HarborNotes-abcdefghijklmnopqrstuvwx12",
                path: "/Demo/Library/Developer/Xcode/DerivedData/HarborNotes-abcdefghijklmnopqrstuvwx12",
                projectName: "HarborNotes",
                projectPath: "/Demo/Projects/HarborNotes/HarborNotes.xcodeproj",
                detectionSource: "DerivedData info.plist WorkspacePath",
                category: .xcodeDerivedData,
                size: ByteSize(allocated: 1_288_490_188, logical: 1_102_004_224),
                lastModified: date.addingTimeInterval(-6 * hour),
                identity: FileIdentity(device: 1, inode: 101, isDirectory: true, isSymlink: false, isRegularFile: false),
                volumeIdentifier: "demo",
                group: .availableForReview,
                reasons: [],
                structureConfirmed: true
            ),
            ArtifactRecord(
                id: "/Demo/Library/Developer/Xcode/DerivedData/CedarCLI-zyxwvutsrqponmlkjihgfedcba98",
                path: "/Demo/Library/Developer/Xcode/DerivedData/CedarCLI-zyxwvutsrqponmlkjihgfedcba98",
                projectName: "CedarCLI",
                projectPath: "/Demo/Projects/CedarCLI/CedarCLI.xcodeproj",
                detectionSource: "DerivedData info.plist WorkspacePath",
                category: .xcodeDerivedData,
                size: ByteSize(allocated: 402_653_184, logical: 388_120_576),
                lastModified: date.addingTimeInterval(-120),
                identity: FileIdentity(device: 1, inode: 102, isDirectory: true, isSymlink: false, isRegularFile: false),
                volumeIdentifier: "demo",
                group: .protected,
                reasons: [.recentlyModified],
                structureConfirmed: true
            ),
            ArtifactRecord(
                id: "/Demo/Projects/HarborNotes/.build",
                path: "/Demo/Projects/HarborNotes/.build",
                projectName: "HarborNotes",
                projectPath: "/Demo/Projects/HarborNotes",
                detectionSource: "SwiftPM .build layout",
                category: .swiftPMBuild,
                size: ByteSize(allocated: 218_103_808, logical: 201_326_592),
                lastModified: date.addingTimeInterval(-8 * hour),
                identity: FileIdentity(device: 1, inode: 201, isDirectory: true, isSymlink: false, isRegularFile: false),
                volumeIdentifier: "demo",
                group: .protected,
                reasons: [.analysisOnly],
                structureConfirmed: true
            ),
            ArtifactRecord(
                id: "/Demo/Projects/LanternSite/node_modules",
                path: "/Demo/Projects/LanternSite/node_modules",
                projectName: "LanternSite",
                projectPath: "/Demo/Projects/LanternSite",
                detectionSource: "node_modules beside package.json",
                category: .nodeModules,
                size: ByteSize(allocated: 96_468_992, logical: 88_080_384),
                lastModified: date.addingTimeInterval(-30 * hour),
                identity: FileIdentity(device: 1, inode: 301, isDirectory: true, isSymlink: false, isRegularFile: false),
                volumeIdentifier: "demo",
                group: .protected,
                reasons: [.analysisOnly],
                structureConfirmed: true
            ),
            ArtifactRecord(
                id: "/Demo/Library/Developer/Xcode/Archives",
                path: "/Demo/Library/Developer/Xcode/Archives",
                projectName: "Xcode Archives",
                projectPath: "/Demo/Library/Developer/Xcode/Archives",
                detectionSource: "Xcode/Archives",
                category: .xcodeArchives,
                size: ByteSize(allocated: 744_488_960, logical: 701_235_200),
                lastModified: date.addingTimeInterval(-80 * hour),
                identity: FileIdentity(device: 1, inode: 401, isDirectory: true, isSymlink: false, isRegularFile: false),
                volumeIdentifier: "demo",
                group: .protected,
                reasons: [.informationalCategory],
                structureConfirmed: true
            ),
            ArtifactRecord(
                id: "/Demo/Library/Developer/CoreSimulator/Devices",
                path: "/Demo/Library/Developer/CoreSimulator/Devices",
                projectName: "Core Simulator",
                projectPath: "/Demo/Library/Developer/CoreSimulator/Devices",
                detectionSource: "CoreSimulator/Devices",
                category: .simulatorData,
                size: ByteSize(allocated: 0, logical: 0, isComplete: false),
                lastModified: nil,
                identity: FileIdentity(device: 1, inode: 501, isDirectory: true, isSymlink: false, isRegularFile: false),
                volumeIdentifier: "demo",
                group: .unknown,
                reasons: [.accessDenied, .informationalCategory],
                structureConfirmed: true
            ),
        ]
    }

    public static func removing(path: String, from snapshot: ScanSnapshot, at date: Date) -> ScanSnapshot {
        let records = snapshot.records.filter { $0.path != path }
        let occupied = records.reduce(ByteSize.zero) { $0 + $1.size }
        let available = records.filter(\.canSelectForTrash).reduce(ByteSize.zero) { $0 + $1.size }
        return ScanSnapshot(
            roots: snapshot.roots,
            records: records,
            occupied: occupied,
            availableToMove: available,
            unknownBytesHint: records.contains { !$0.size.isComplete || $0.group == .unknown },
            scannedAt: date,
            cancelled: false,
            notes: snapshot.notes
        )
    }
}
