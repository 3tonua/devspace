import Foundation

public enum StandardDirectories: Sendable {
    /// Suggested locations the user may add explicitly. DevSpace never scans them on its own.
    public static func suggested(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [ScanRoot] {
        [
            ScanRoot(
                path: home.appendingPathComponent("Library/Developer/Xcode/DerivedData").path,
                kind: .standardDerivedData
            ),
        ]
    }
}
