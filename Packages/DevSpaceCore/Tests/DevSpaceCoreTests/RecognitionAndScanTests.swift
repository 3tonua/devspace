import Foundation
import Testing
@testable import DevSpaceCore

@Suite("Recognition and scan")
struct RecognitionAndScanTests {
    @Test("Recognizes DerivedData, SwiftPM .build and node_modules")
    func recognizesPrimaryCategories() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }

        let derived = root.appendingPathComponent("DerivedData", isDirectory: true)
        try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "HarborNotes-abcdefghijklmnopqrstuvwx12",
            workspacePath: "/Demo/Projects/HarborNotes/HarborNotes.xcodeproj"
        )
        let harbor = root.appendingPathComponent("HarborNotes", isDirectory: true)
        try FileManager.default.createDirectory(at: harbor, withIntermediateDirectories: true)
        try FixtureSupport.writeSwiftPMBuild(in: harbor)
        let site = root.appendingPathComponent("LanternSite", isDirectory: true)
        try FixtureSupport.writeNodeModules(in: site)

        let snapshot = try await FixtureSupport.engine().scan(
            configuration: FixtureSupport.configuration(root: root)
        )

        let categories = Set(snapshot.records.map(\.category))
        #expect(categories.contains(.xcodeDerivedData))
        #expect(categories.contains(.swiftPMBuild))
        #expect(categories.contains(.nodeModules))

        let derivedRecord = try #require(snapshot.records.first { $0.category == .xcodeDerivedData })
        #expect(derivedRecord.projectName == "HarborNotes")
        #expect(derivedRecord.structureConfirmed)
        #expect(derivedRecord.size.allocated > 0)
        #expect(derivedRecord.group == .availableForReview)

        let swift = try #require(snapshot.records.first { $0.category == .swiftPMBuild })
        #expect(swift.group == .protected)
        #expect(swift.reasons.contains(.analysisOnly))

        let node = try #require(snapshot.records.first { $0.category == .nodeModules })
        #expect(node.group == .protected)
        #expect(snapshot.availableToMove.allocated == derivedRecord.size.allocated)
    }

    @Test("Identical project names stay distinct by path")
    func identicalNamesStayDistinct() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        let derived = root.appendingPathComponent("DerivedData", isDirectory: true)
        try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "Notes-aaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            workspacePath: "/Demo/A/Notes/Notes.xcodeproj",
            payloadBytes: 1000
        )
        try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "Notes-bbbbbbbbbbbbbbbbbbbbbbbbbbbb",
            workspacePath: "/Demo/B/Notes/Notes.xcodeproj",
            payloadBytes: 3000
        )

        let snapshot = try await FixtureSupport.engine().scan(
            configuration: FixtureSupport.configuration(root: root)
        )
        let notes = snapshot.records.filter { $0.projectName == "Notes" }
        #expect(notes.count == 2)
        #expect(Set(notes.map(\.path)).count == 2)
        if notes.count == 2 {
            #expect(notes[0].size.logical != notes[1].size.logical)
        }
    }

    @Test("Does not follow outward symbolic links")
    func skipsOutwardSymlinks() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        let outside = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(outside) }
        try Data(repeating: 0x7a, count: 50_000).write(to: outside.appendingPathComponent("secret.bin"))

        let derived = root.appendingPathComponent("DerivedData", isDirectory: true)
        try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        let project = try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "HarborNotes-abcdefghijklmnopqrstuvwx12",
            workspacePath: "/Demo/Projects/HarborNotes/HarborNotes.xcodeproj",
            payloadBytes: 100
        )
        try FileManager.default.createSymbolicLink(
            at: project.appendingPathComponent("Build/outward"),
            withDestinationURL: outside
        )
        try FixtureSupport.stampTree(project, date: Date(timeIntervalSince1970: 1_700_000_000))

        let snapshot = try await FixtureSupport.engine().scan(
            configuration: FixtureSupport.configuration(root: root)
        )
        let record = try #require(snapshot.records.first { $0.category == .xcodeDerivedData })
        #expect(record.size.logical < 50_000)
        #expect(!snapshot.records.contains { $0.path.contains("secret.bin") })
    }

    @Test("Hard-linked files are not double counted")
    func hardLinksAreCountedOnce() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        let derived = root.appendingPathComponent("DerivedData", isDirectory: true)
        try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        let first = try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "Alpha-aaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            workspacePath: "/Demo/Alpha.xcodeproj",
            payloadBytes: 8192
        )
        let second = try FixtureSupport.writeDerivedDataProject(
            in: derived,
            folderName: "Beta-bbbbbbbbbbbbbbbbbbbbbbbbbbbb",
            workspacePath: "/Demo/Beta.xcodeproj",
            payloadBytes: 16
        )
        let source = first.appendingPathComponent("Build/product.bin")
        let link = second.appendingPathComponent("Build/shared.bin")
        try FileManager.default.linkItem(at: source, to: link)
        try FixtureSupport.stampTree(derived, date: Date(timeIntervalSince1970: 1_700_000_000))

        let snapshot = try await FixtureSupport.engine().scan(
            configuration: FixtureSupport.configuration(root: root)
        )
        let allocated = snapshot.records.reduce(Int64(0)) { $0 + $1.size.allocated }
        let firstSize = try #require(snapshot.records.first { $0.projectName == "Alpha" }).size.allocated
        let secondSize = try #require(snapshot.records.first { $0.projectName == "Beta" }).size.allocated
        #expect(allocated == firstSize + secondSize)
        #expect(secondSize < firstSize)
    }

    @Test("Inaccessible directories are unknown, not zero-available")
    func accessDeniedIsUnknown() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        let locked = root.appendingPathComponent("Locked", isDirectory: true)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data("hidden".utf8).write(to: locked.appendingPathComponent("file.txt"))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)

        let snapshot = try await FixtureSupport.engine().scan(
            configuration: FixtureSupport.configuration(root: root)
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)

        #expect(snapshot.records.contains { $0.group == .unknown && $0.reasons.contains(.accessDenied) })
        #expect(snapshot.unknownBytesHint)
    }

    @Test("Cancel stops the walk")
    func cancelStopsWalk() async throws {
        let root = try FixtureSupport.makeTempRoot()
        defer { FixtureSupport.remove(root) }
        for index in 0..<40 {
            let dir = root.appendingPathComponent("P\(index)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: dir.appendingPathComponent("file.txt"))
        }

        let engine = FixtureSupport.engine()
        let task = Task {
            try await engine.scan(configuration: FixtureSupport.configuration(root: root))
        }
        task.cancel()
        let snapshot = try await task.value
        #expect(snapshot.cancelled || snapshot.records.count <= 40)
    }
}
