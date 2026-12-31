import Foundation

public struct Measurement: Sendable {
    public var size: ByteSize
    public var lastModified: Date?
    public var inaccessibleCount: Int
    public var skippedSymlinks: Int
    public var skippedCloudItems: Int
    public var skippedOtherVolumes: Int

    public init(
        size: ByteSize,
        lastModified: Date?,
        inaccessibleCount: Int,
        skippedSymlinks: Int,
        skippedCloudItems: Int,
        skippedOtherVolumes: Int
    ) {
        self.size = size
        self.lastModified = lastModified
        self.inaccessibleCount = inaccessibleCount
        self.skippedSymlinks = skippedSymlinks
        self.skippedCloudItems = skippedCloudItems
        self.skippedOtherVolumes = skippedOtherVolumes
    }
}

public struct DirectoryMeasurer: Sendable {
    public var fileSystem: FileSystem

    public init(fileSystem: FileSystem) {
        self.fileSystem = fileSystem
    }

    public func measure(
        _ root: URL,
        volumeIdentifier: String?,
        seenInodes: inout Set<FileIdentity>,
        isCancelled: () -> Bool
    ) throws -> Measurement {
        var allocated: Int64 = 0
        var logical: Int64 = 0
        var lastModified: Date?
        var inaccessible = 0
        var skippedSymlinks = 0
        var skippedCloud = 0
        var skippedVolumes = 0
        var complete = true

        func consider(_ entry: DirectoryEntry) {
            if let modified = entry.modified {
                if lastModified == nil || modified > lastModified! {
                    lastModified = modified
                }
            }
        }

        func walk(_ url: URL) throws {
            if isCancelled() { throw DevSpaceError.cancelled }
            let entry: DirectoryEntry
            do {
                entry = try fileSystem.entry(at: url)
            } catch FileSystemError.accessDenied {
                inaccessible += 1
                complete = false
                return
            } catch FileSystemError.notFound {
                return
            }

            consider(entry)

            if entry.identity.isSymlink {
                skippedSymlinks += 1
                return
            }
            if let volumeIdentifier, let other = entry.volumeIdentifier, other != volumeIdentifier {
                skippedVolumes += 1
                return
            }
            if entry.isUbiquitous && !entry.isDownloaded {
                skippedCloud += 1
                complete = false
                return
            }

            let inodeKey = FileIdentity(
                device: entry.identity.device,
                inode: entry.identity.inode,
                isDirectory: false,
                isSymlink: false,
                isRegularFile: false
            )
            let alreadyCounted = seenInodes.contains(inodeKey)
            if !alreadyCounted {
                seenInodes.insert(inodeKey)
                allocated += entry.allocated
                logical += entry.logical
            }

            guard entry.identity.isDirectory else { return }

            let children: [DirectoryEntry]
            do {
                children = try fileSystem.contents(of: url)
            } catch FileSystemError.accessDenied {
                inaccessible += 1
                complete = false
                return
            }

            for child in children {
                try walk(child.url)
            }
        }

        try walk(root)
        return Measurement(
            size: ByteSize(allocated: allocated, logical: logical, isComplete: complete && inaccessible == 0),
            lastModified: lastModified,
            inaccessibleCount: inaccessible,
            skippedSymlinks: skippedSymlinks,
            skippedCloudItems: skippedCloud,
            skippedOtherVolumes: skippedVolumes
        )
    }
}
