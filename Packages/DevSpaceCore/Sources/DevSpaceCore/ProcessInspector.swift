import Darwin
import Foundation

public protocol ProcessInspecting: Sendable {
    func runningToolNames() -> Set<String>
    func isSharedBuildLockHeld() -> Bool
}

public struct LiveProcessInspector: ProcessInspecting {
    public static let watchedTools: Set<String> = [
        "xcodebuild",
        "XCBBuildService",
        "swift-build",
        "swift-frontend",
        "SwiftBuild",
        "Xcode",
    ]

    public var lockDirectory: String

    public init(lockDirectory: String = "/tmp/lunora-mac-validation.lock") {
        self.lockDirectory = lockDirectory
    }

    public func runningToolNames() -> Set<String> {
        var names: Set<String> = []
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else {
            return names
        }
        let count = size / MemoryLayout<kinfo_proc>.stride
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: count)
        let result = processes.withUnsafeMutableBytes { buffer -> Int32 in
            sysctl(&mib, 4, buffer.baseAddress, &size, nil, 0)
        }
        guard result == 0 else { return names }
        let actual = size / MemoryLayout<kinfo_proc>.stride
        for index in 0..<actual {
            let comm = processes[index].kp_proc.p_comm
            let name = withUnsafeBytes(of: comm) { raw -> String in
                let bytes = raw.bindMemory(to: CChar.self)
                guard let base = bytes.baseAddress else { return "" }
                return String(cString: base)
            }
            if Self.watchedTools.contains(name) {
                names.insert(name)
            }
        }
        return names
    }

    public func isSharedBuildLockHeld() -> Bool {
        var st = stat()
        return lstat(lockDirectory, &st) == 0
    }
}

public struct StubProcessInspector: ProcessInspecting {
    public var tools: Set<String>
    public var lockHeld: Bool

    public init(tools: Set<String> = [], lockHeld: Bool = false) {
        self.tools = tools
        self.lockHeld = lockHeld
    }

    public func runningToolNames() -> Set<String> { tools }

    public func isSharedBuildLockHeld() -> Bool { lockHeld }
}
