import Foundation
import Testing
@testable import DevSpaceCore

@Suite("Safety and Trash plan")
struct SafetyAndTrashTests {
    @Test("Active builds protect DerivedData")
    func activeBuildProtects() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        let derived = root.appendingPathComponent("DerivedData", isDirectory: true)
        try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "HarborNotes-abcdefghijklmnopqrstuvwx12",
            workspacePath: "/Demo/HarborNotes.xcodeproj"
        )

        let snapshot = try await FixtureSupport.engine(tools: ["xcodebuild"]).scan(
            configuration: FixtureSupport.configuration(root: root)
        )
        let record = try #require(snapshot.records.first { $0.category == .xcodeDerivedData })
        #expect(record.group == .protected)
        #expect(record.reasons.contains(.activeBuild))
        #expect(!record.canSelectForTrash)
    }

    @Test("Shared Mac lock protects DerivedData")
    func sharedLockProtects() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        let derived = root.appendingPathComponent("DerivedData", isDirectory: true)
        try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "HarborNotes-abcdefghijklmnopqrstuvwx12",
            workspacePath: "/Demo/HarborNotes.xcodeproj"
        )

        let snapshot = try await FixtureSupport.engine(lockHeld: true).scan(
            configuration: FixtureSupport.configuration(root: root)
        )
        let record = try #require(snapshot.records.first { $0.category == .xcodeDerivedData })
        #expect(record.group == .protected)
        #expect(record.reasons.contains(.sharedBuildLock))
    }

    @Test("Recently modified DerivedData stays protected")
    func recentlyModifiedProtects() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        let derived = root.appendingPathComponent("DerivedData", isDirectory: true)
        try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "HarborNotes-abcdefghijklmnopqrstuvwx12",
            workspacePath: "/Demo/HarborNotes.xcodeproj",
            modified: now.addingTimeInterval(-60)
        )

        let snapshot = try await FixtureSupport.engine(now: now).scan(
            configuration: FixtureSupport.configuration(root: root)
        )
        let record = try #require(snapshot.records.first { $0.category == .xcodeDerivedData })
        #expect(record.group == .protected)
        #expect(record.reasons.contains(.recentlyModified))
    }

    @Test("Pinned projects stay protected")
    func pinnedProtects() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        let derived = root.appendingPathComponent("DerivedData", isDirectory: true)
        try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        let project = try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "HarborNotes-abcdefghijklmnopqrstuvwx12",
            workspacePath: "/Demo/HarborNotes.xcodeproj"
        )

        let snapshot = try await FixtureSupport.engine().scan(
            configuration: FixtureSupport.configuration(root: root, pinned: [project.path])
        )
        let record = try #require(snapshot.records.first { $0.category == .xcodeDerivedData })
        #expect(record.group == .protected)
        #expect(record.reasons.contains(.pinnedProject))
    }

    @Test("Moves one eligible DerivedData directory through the replaceable executor")
    func trashHappyPath() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        let derived = root.appendingPathComponent("DerivedData", isDirectory: true)
        try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        let project = try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "HarborNotes-abcdefghijklmnopqrstuvwx12",
            workspacePath: "/Demo/HarborNotes.xcodeproj"
        )

        let configuration = FixtureSupport.configuration(root: root)
        let engine = FixtureSupport.engine()
        let snapshot = try await engine.scan(configuration: configuration)
        let record = try #require(snapshot.records.first { $0.canSelectForTrash })
        let planner = FixtureSupport.planner()
        let plan = try planner.makePlan(selection: [record], snapshot: snapshot, configuration: configuration)
        #expect(plan.items.map(\.path) == [project.path])

        let executor = RecordingTrashExecutor()
        let result = planner.execute(plan: plan, configuration: configuration, executor: executor)
        #expect(result.results.first?.outcome == .moved)
        #expect(executor.moved.map(\.path) == [project.path])
        #expect(!FileManager.default.fileExists(atPath: project.path))

        let rescanned = try await engine.scan(configuration: configuration)
        #expect(!rescanned.records.contains { $0.path == project.path })
        #expect(rescanned.occupied.allocated < snapshot.occupied.allocated)
    }

    @Test("Replacement between selection and confirmation is refused")
    func replacementIsRefused() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        let derived = root.appendingPathComponent("DerivedData", isDirectory: true)
        try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        let project = try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "HarborNotes-abcdefghijklmnopqrstuvwx12",
            workspacePath: "/Demo/HarborNotes.xcodeproj"
        )

        let configuration = FixtureSupport.configuration(root: root)
        let snapshot = try await FixtureSupport.engine().scan(configuration: configuration)
        let record = try #require(snapshot.records.first { $0.canSelectForTrash })
        let planner = FixtureSupport.planner()
        let plan = try planner.makePlan(selection: [record], snapshot: snapshot, configuration: configuration)

        try FileManager.default.removeItem(at: project)
        try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "HarborNotes-abcdefghijklmnopqrstuvwx12",
            workspacePath: "/Demo/HarborNotes.xcodeproj"
        )

        let executor = RecordingTrashExecutor()
        let result = planner.execute(plan: plan, configuration: configuration, executor: executor)
        #expect(result.results.first?.outcome == .refused)
        #expect(executor.moved.isEmpty)
        #expect(FileManager.default.fileExists(atPath: project.path))
        #expect(result.shouldRescan)
    }

    @Test("Symlink substitution is refused")
    func symlinkSubstitutionIsRefused() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        let outside = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(outside) }
        let derived = root.appendingPathComponent("DerivedData", isDirectory: true)
        try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        let project = try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "HarborNotes-abcdefghijklmnopqrstuvwx12",
            workspacePath: "/Demo/HarborNotes.xcodeproj"
        )

        let configuration = FixtureSupport.configuration(root: root)
        let snapshot = try await FixtureSupport.engine().scan(configuration: configuration)
        let record = try #require(snapshot.records.first { $0.canSelectForTrash })
        let planner = FixtureSupport.planner()
        let plan = try planner.makePlan(selection: [record], snapshot: snapshot, configuration: configuration)

        try FileManager.default.removeItem(at: project)
        try FileManager.default.createSymbolicLink(at: project, withDestinationURL: outside)

        let executor = RecordingTrashExecutor()
        let result = planner.execute(plan: plan, configuration: configuration, executor: executor)
        #expect(result.results.first?.outcome == .refused)
        #expect(executor.moved.isEmpty)
        #expect(FileManager.default.fileExists(atPath: outside.path))
    }

    @Test("Trash executor errors are reported per object")
    func trashErrorIsReported() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        let derived = root.appendingPathComponent("DerivedData", isDirectory: true)
        try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        let project = try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "HarborNotes-abcdefghijklmnopqrstuvwx12",
            workspacePath: "/Demo/HarborNotes.xcodeproj"
        )

        let configuration = FixtureSupport.configuration(root: root)
        let snapshot = try await FixtureSupport.engine().scan(configuration: configuration)
        let record = try #require(snapshot.records.first { $0.canSelectForTrash })
        let planner = FixtureSupport.planner()
        let plan = try planner.makePlan(selection: [record], snapshot: snapshot, configuration: configuration)
        let executor = RecordingTrashExecutor(error: RecordingTrashExecutor.Failure("disk busy"))
        let result = planner.execute(plan: plan, configuration: configuration, executor: executor)
        #expect(result.results.first?.outcome == .failed)
        #expect(FileManager.default.fileExists(atPath: project.path))
    }

    @Test("Analysis-only categories cannot enter a Trash plan")
    func analysisOnlyCannotBeTrashed() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        let harbor = root.appendingPathComponent("HarborNotes", isDirectory: true)
        try FileManager.default.createDirectory(at: harbor, withIntermediateDirectories: true)
        try FixtureSupport.writeSwiftPMBuild(in: harbor)

        let configuration = FixtureSupport.configuration(root: root)
        let snapshot = try await FixtureSupport.engine().scan(configuration: configuration)
        let record = try #require(snapshot.records.first { $0.category == .swiftPMBuild })
        #expect(throws: DevSpaceError.ineligibleSelection) {
            try FixtureSupport.planner().makePlan(
                selection: [record],
                snapshot: snapshot,
                configuration: configuration
            )
        }
    }

    @Test("A starting build after selection refuses Trash")
    func buildRaceIsRefused() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        let derived = root.appendingPathComponent("DerivedData", isDirectory: true)
        try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "HarborNotes-abcdefghijklmnopqrstuvwx12",
            workspacePath: "/Demo/HarborNotes.xcodeproj"
        )

        let configuration = FixtureSupport.configuration(root: root)
        let snapshot = try await FixtureSupport.engine().scan(configuration: configuration)
        let record = try #require(snapshot.records.first { $0.canSelectForTrash })
        let planner = FixtureSupport.planner()
        let plan = try planner.makePlan(selection: [record], snapshot: snapshot, configuration: configuration)

        let racing = FixtureSupport.planner(tools: ["xcodebuild"])
        let executor = RecordingTrashExecutor()
        let result = racing.execute(plan: plan, configuration: configuration, executor: executor)
        #expect(result.results.first?.outcome == .refused)
        #expect(executor.moved.isEmpty)
    }

    @Test("Demo catalog never uses real home paths")
    func demoCatalogIsFictional() {
        let snapshot = DemoCatalog.snapshot(at: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(snapshot.records.allSatisfy { $0.path.hasPrefix("/Demo/") })
        #expect(snapshot.records.contains { $0.canSelectForTrash })
        #expect(snapshot.availableToMove.allocated > 0)
        #expect(!snapshot.records.contains { $0.path.contains("/Users/") })
    }
}
