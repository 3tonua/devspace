import Foundation

public enum ByteFormatting: Sendable {
    public static func disk(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: bytes)
    }

    public static func allocatedAndLogical(_ size: ByteSize) -> String {
        let allocated = disk(size.allocated)
        let logical = disk(size.logical)
        if size.isComplete {
            return "\(allocated) on disk · \(logical) logical"
        }
        return "\(allocated) on disk (incomplete) · \(logical) logical"
    }
}
