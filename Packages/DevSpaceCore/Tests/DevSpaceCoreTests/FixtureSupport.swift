import Foundation
@testable import DevSpaceCore

enum FixtureSupport {
    static func makeTempRoot() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DevSpaceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return URL(fileURLWithPath: PathSafety.realPath(url.path), isDirectory: true)
    }

    static func remove(_ url: URL) {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        try? FileManager.default.removeItem(at: url)
    }

    @discardableResult
    static func writeDerivedDataProject(
        in derivedData: URL,
        folderName: String,
        workspacePath: String,
        payloadBytes: Int = 4096,
        modified: Date = Date(timeIntervalSince1970: 1_700_000_000)
    ) throws -> URL {
        let project = derivedData.appendingPathComponent(folderName, isDirectory: true)
        try FileManager.default.createDirectory(
            at: project.appendingPathComponent("Build", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: project.appendingPathComponent("Logs", isDirectory: true),
            withIntermediateDirectories: true
        )
        let plist: [String: Any] = ["WorkspacePath": workspacePath]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: project.appendingPathComponent("info.plist"))
        let payload = Data(repeating: 0x61, count: payloadBytes)
        try payload.write(to: project.appendingPathComponent("Build/product.bin"))
        try stampTree(project, date: modified)
        return project
    }

    static func writeSwiftPMBuild(in project: URL, modified: Date = Date(timeIntervalSince1970: 1_700_000_000)) throws {
        let build = project.appendingPathComponent(".build/debug", isDirectory: true)
        try FileManager.default.createDirectory(at: build, withIntermediateDirectories: true)
        try Data(repeating: 0x62, count: 2048).write(to: build.appendingPathComponent("tool"))
        try stampTree(project.appendingPathComponent(".build"), date: modified)
    }

    static func writeNodeModules(in project: URL, modified: Date = Date(timeIntervalSince1970: 1_700_000_000)) throws {
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try #"{"name":"lantern"}"#.data(using: .utf8)!.write(to: project.appendingPathComponent("package.json"))
        let module = project.appendingPathComponent("node_modules/left-pad", isDirectory: true)
        try FileManager.default.createDirectory(at: module, withIntermediateDirectories: true)
        try Data(repeating: 0x63, count: 1024).write(to: module.appendingPathComponent("index.js"))
        try stampTree(project.appendingPathComponent("node_modules"), date: modified)
    }

    static func stampTree(_ root: URL, date: Date) throws {
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: root.path)
        while let item = enumerator?.nextObject() as? URL {
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: item.path)
        }
    }

    static func engine(
        now: Date = Date(timeIntervalSince1970: 1_800_000_000),
        tools: Set<String> = [],
        lockHeld: Bool = false
    ) -> ScanEngine {
        ScanEngine(
            fileSystem: LiveFileSystem(),
            clock: FrozenClock(now),
            processes: StubProcessInspector(tools: tools, lockHeld: lockHeld)
        )
    }

    static func planner(
        now: Date = Date(timeIntervalSince1970: 1_800_000_000),
        tools: Set<String> = [],
        lockHeld: Bool = false
    ) -> TrashPlanner {
        TrashPlanner(
            fileSystem: LiveFileSystem(),
            clock: FrozenClock(now),
            processes: StubProcessInspector(tools: tools, lockHeld: lockHeld)
        )
    }

    static func configuration(root: URL, pinned: [String] = [], recent: TimeInterval = 30 * 60) -> ScanConfiguration {
        ScanConfiguration(
            roots: [ScanRoot(path: root.path)],
            pinnedProjectPaths: pinned,
            recentModificationInterval: recent,
            treatSharedLockAsActivity: true
        )
    }
}
