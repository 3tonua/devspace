import Foundation

public protocol TrashExecuting: Sendable {
    func moveToTrash(_ url: URL) throws
}

/// Moves an item with FileManager.trashItem. There is no physical-delete fallback.
public struct SystemTrashExecutor: TrashExecuting {
    public init() {}

    public func moveToTrash(_ url: URL) throws {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
    }
}

public final class RecordingTrashExecutor: TrashExecuting, @unchecked Sendable {
    public struct Failure: Error {
        public var message: String
        public init(_ message: String) { self.message = message }
    }

    private let lock = NSLock()
    private var _moved: [URL] = []
    public var error: Error?
    public var onMove: (@Sendable (URL) throws -> Void)?

    public init(error: Error? = nil) {
        self.error = error
    }

    public var moved: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return _moved
    }

    public func moveToTrash(_ url: URL) throws {
        if let error { throw error }
        try onMove?(url)
        lock.lock()
        _moved.append(url)
        lock.unlock()
        // Tests never touch the system Trash. The replaceable executor records the path
        // and removes the synthetic fixture so a rescan can observe the difference.
        try FileManager.default.removeItem(at: url)
    }
}

/// Demo and analysis-only builds refuse every real Trash request.
public struct RefusingTrashExecutor: TrashExecuting {
    public var message: String

    public init(message: String = "Trash is disabled") {
        self.message = message
    }

    public func moveToTrash(_ url: URL) throws {
        throw RecordingTrashExecutor.Failure(message)
    }
}
