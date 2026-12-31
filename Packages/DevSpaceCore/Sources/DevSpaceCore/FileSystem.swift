import Darwin
import Foundation

public struct DirectoryEntry: Hashable, Sendable {
    public var name: String
    public var url: URL
    public var identity: FileIdentity
    public var allocated: Int64
    public var logical: Int64
    public var modified: Date?
    public var volumeIdentifier: String?
    public var isUbiquitous: Bool
    public var isDownloaded: Bool
    public var linkCount: UInt16

    public init(
        name: String,
        url: URL,
        identity: FileIdentity,
        allocated: Int64,
        logical: Int64,
        modified: Date?,
        volumeIdentifier: String?,
        isUbiquitous: Bool,
        isDownloaded: Bool,
        linkCount: UInt16
    ) {
        self.name = name
        self.url = url
        self.identity = identity
        self.allocated = allocated
        self.logical = logical
        self.modified = modified
        self.volumeIdentifier = volumeIdentifier
        self.isUbiquitous = isUbiquitous
        self.isDownloaded = isDownloaded
        self.linkCount = linkCount
    }
}

public enum FileSystemError: Error, Sendable {
    case notFound
    case accessDenied
    case io(String)
}

public protocol FileSystem: Sendable {
    func identity(at url: URL) throws -> FileIdentity
    func entry(at url: URL) throws -> DirectoryEntry
    func contents(of directory: URL) throws -> [DirectoryEntry]
    func fileExists(at url: URL) -> Bool
    func isReadable(at url: URL) -> Bool
    func volumeIdentifier(at url: URL) throws -> String?
    func data(at url: URL) throws -> Data
}

public struct LiveFileSystem: FileSystem {
    public init() {}

    public func identity(at url: URL) throws -> FileIdentity {
        try statIdentity(at: url).identity
    }

    public func entry(at url: URL) throws -> DirectoryEntry {
        let info = try statIdentity(at: url)
        let values = try? url.resourceValues(forKeys: [
            .volumeIdentifierKey,
            .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey,
            .contentModificationDateKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey,
        ])
        let allocated: Int64
        if let total = values?.totalFileAllocatedSize {
            allocated = Int64(total)
        } else if let file = values?.fileAllocatedSize {
            allocated = Int64(file)
        } else {
            allocated = info.allocated
        }
        let logical = values?.fileSize.map(Int64.init) ?? info.logical
        let ubiquitous = values?.isUbiquitousItem ?? false
        let downloaded: Bool
        if ubiquitous {
            downloaded = values?.ubiquitousItemDownloadingStatus == .current
        } else {
            downloaded = true
        }
        return DirectoryEntry(
            name: url.lastPathComponent,
            url: url,
            identity: info.identity,
            allocated: allocated,
            logical: logical,
            modified: values?.contentModificationDate ?? info.modified,
            volumeIdentifier: volumeIdentifierString(values?.volumeIdentifier) ?? String(info.identity.device),
            isUbiquitous: ubiquitous,
            isDownloaded: downloaded,
            linkCount: info.linkCount
        )
    }

    public func contents(of directory: URL) throws -> [DirectoryEntry] {
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        } catch let error as NSError {
            if error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError {
                throw FileSystemError.accessDenied
            }
            if error.domain == NSPOSIXErrorDomain && (error.code == Int(EACCES) || error.code == Int(EPERM)) {
                throw FileSystemError.accessDenied
            }
            throw FileSystemError.io(error.localizedDescription)
        }
        return names.compactMap { name in
            let child = directory.appendingPathComponent(name)
            do {
                return try entry(at: child)
            } catch {
                return nil
            }
        }
    }

    public func fileExists(at url: URL) -> Bool {
        var st = stat()
        return lstat(url.path, &st) == 0
    }

    public func isReadable(at url: URL) -> Bool {
        access(url.path, R_OK) == 0
    }

    public func volumeIdentifier(at url: URL) throws -> String? {
        let values = try url.resourceValues(forKeys: [.volumeIdentifierKey])
        if let identifier = volumeIdentifierString(values.volumeIdentifier) {
            return identifier
        }
        return String(try identity(at: url).device)
    }

    public func data(at url: URL) throws -> Data {
        do {
            return try Data(contentsOf: url, options: [.mappedIfSafe])
        } catch let error as NSError {
            if error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError {
                throw FileSystemError.accessDenied
            }
            throw FileSystemError.io(error.localizedDescription)
        }
    }

    private struct StatInfo {
        var identity: FileIdentity
        var allocated: Int64
        var logical: Int64
        var modified: Date?
        var linkCount: UInt16
    }

    private func statIdentity(at url: URL) throws -> StatInfo {
        var st = stat()
        let result = lstat(url.path, &st)
        if result != 0 {
            if errno == ENOENT {
                throw FileSystemError.notFound
            }
            if errno == EACCES || errno == EPERM {
                throw FileSystemError.accessDenied
            }
            throw FileSystemError.io(String(cString: strerror(errno)))
        }
        let mode = st.st_mode
        let identity = FileIdentity(
            device: UInt64(st.st_dev),
            inode: UInt64(st.st_ino),
            isDirectory: (mode & S_IFMT) == S_IFDIR,
            isSymlink: (mode & S_IFMT) == S_IFLNK,
            isRegularFile: (mode & S_IFMT) == S_IFREG
        )
        let modified = Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec))
        return StatInfo(
            identity: identity,
            allocated: Int64(st.st_blocks) * 512,
            logical: Int64(st.st_size),
            modified: modified,
            linkCount: UInt16(st.st_nlink)
        )
    }

    private func volumeIdentifierString(_ value: (any NSCopying & NSSecureCoding & NSObjectProtocol)?) -> String? {
        guard let value else { return nil }
        if let data = value as? Data {
            return data.map { String(format: "%02x", $0) }.joined()
        }
        if let uuid = value as? UUID {
            return uuid.uuidString
        }
        return String(describing: value)
    }
}

public enum PathSafety: Sendable {
    public static func standardized(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }

    /// Resolves existing system prefixes such as `/var` → `/private/var`.
    /// Nested symbolic links below the chosen root are still refused separately.
    public static func realPath(_ path: String) -> String {
        path.withCString { cString in
            guard let resolved = realpath(cString, nil) else {
                return standardized(path)
            }
            defer { free(resolved) }
            return String(cString: resolved)
        }
    }

    public static func isInside(_ path: String, root: String) -> Bool {
        let candidate = realPath(path)
        let allowed = realPath(root)
        if candidate == allowed { return true }
        let prefix = allowed.hasSuffix("/") ? allowed : allowed + "/"
        return candidate.hasPrefix(prefix)
    }

    public static func isInsideAny(_ path: String, roots: [String]) -> Bool {
        roots.contains { isInside(path, root: $0) }
    }

    /// Returns true if the chosen root itself is a symbolic link.
    public static func rootIsSymlink(_ root: String, fileSystem: FileSystem) -> Bool {
        let url = URL(fileURLWithPath: standardized(root))
        guard fileSystem.fileExists(at: url) else { return false }
        return (try? fileSystem.identity(at: url))?.isSymlink == true
    }

    /// Walks components from `root` to `path` and refuses if any of those components is a symlink.
    /// System prefixes above the chosen root, such as `/var`, are ignored.
    public static func hasSymlinkComponent(_ path: String, under root: String, fileSystem: FileSystem) -> Bool {
        let resolvedRoot = realPath(root)
        let resolvedPath = realPath(path)
        guard isInside(resolvedPath, root: resolvedRoot) else { return true }
        if resolvedPath == resolvedRoot { return false }

        let rootParts = resolvedRoot.split(separator: "/", omittingEmptySubsequences: true)
        let pathParts = resolvedPath.split(separator: "/", omittingEmptySubsequences: true)
        var current = resolvedRoot
        for part in pathParts.dropFirst(rootParts.count) {
            current += "/" + part
            let url = URL(fileURLWithPath: current)
            guard fileSystem.fileExists(at: url) else { continue }
            if let identity = try? fileSystem.identity(at: url), identity.isSymlink {
                return true
            }
        }
        return false
    }

    public static func hasSymlinkComponent(_ path: String, underAny roots: [String], fileSystem: FileSystem) -> Bool {
        guard let root = roots.first(where: { isInside(path, root: $0) }) else { return true }
        return hasSymlinkComponent(path, under: root, fileSystem: fileSystem)
    }

    public static func matchingRoot(for path: String, roots: [ScanRoot]) -> ScanRoot? {
        roots
            .filter { isInside(path, root: $0.path) }
            .max { realPath($0.path).count < realPath($1.path).count }
    }
}
