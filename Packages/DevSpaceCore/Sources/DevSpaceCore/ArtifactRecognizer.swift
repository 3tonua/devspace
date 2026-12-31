import Foundation

public struct Recognition: Sendable {
    public var category: ArtifactCategory
    public var projectName: String
    public var projectPath: String?
    public var detectionSource: String
    public var structureConfirmed: Bool

    public init(
        category: ArtifactCategory,
        projectName: String,
        projectPath: String?,
        detectionSource: String,
        structureConfirmed: Bool
    ) {
        self.category = category
        self.projectName = projectName
        self.projectPath = projectPath
        self.detectionSource = detectionSource
        self.structureConfirmed = structureConfirmed
    }
}

public struct ArtifactRecognizer: Sendable {
    public var fileSystem: FileSystem

    public init(fileSystem: FileSystem) {
        self.fileSystem = fileSystem
    }

    public func recognize(directory url: URL, parent: URL?) -> Recognition? {
        let name = url.lastPathComponent
        if name == ".git" || name == "Source" || name == "Sources" {
            return nil
        }

        if let derived = recognizeDerivedDataProject(url, parent: parent) {
            return derived
        }
        if name == ".build", let swiftPM = recognizeSwiftPMBuild(url) {
            return swiftPM
        }
        if name == "node_modules", let node = recognizeNodeModules(url) {
            return node
        }
        if let informational = recognizeInformational(url, parent: parent) {
            return informational
        }
        return nil
    }

    public func isDerivedDataContainer(_ url: URL) -> Bool {
        url.lastPathComponent == "DerivedData"
    }

    public func confirmDerivedDataStructure(_ url: URL) -> Bool {
        let markers = ["info.plist", "Build", "Logs", "Index.noindex", "Index", "ModuleCache.noindex"]
        var hits = 0
        for marker in markers {
            if fileSystem.fileExists(at: url.appendingPathComponent(marker)) {
                hits += 1
            }
        }
        let hasInfo = fileSystem.fileExists(at: url.appendingPathComponent("info.plist"))
        let hasBuildOrLogs =
            fileSystem.fileExists(at: url.appendingPathComponent("Build"))
            || fileSystem.fileExists(at: url.appendingPathComponent("Logs"))
        return hasInfo && hasBuildOrLogs && hits >= 2
    }

    private func recognizeDerivedDataProject(_ url: URL, parent: URL?) -> Recognition? {
        let parentIsDerivedData = parent?.lastPathComponent == "DerivedData"
        let looksLikeHashName = Self.derivedDataFolderName(url.lastPathComponent) != nil
        guard parentIsDerivedData || looksLikeHashName else { return nil }
        guard confirmDerivedDataStructure(url) else {
            if parentIsDerivedData && looksLikeHashName {
                let parsed = Self.derivedDataFolderName(url.lastPathComponent)
                return Recognition(
                    category: .xcodeDerivedData,
                    projectName: parsed?.project ?? url.lastPathComponent,
                    projectPath: workspacePath(in: url),
                    detectionSource: "DerivedData folder name without confirmed structure",
                    structureConfirmed: false
                )
            }
            return nil
        }

        let workspace = workspacePath(in: url)
        let parsed = Self.derivedDataFolderName(url.lastPathComponent)
        let projectName: String
        if let workspace {
            projectName = URL(fileURLWithPath: workspace).deletingPathExtension().lastPathComponent
        } else if let parsed {
            projectName = parsed.project
        } else {
            projectName = url.lastPathComponent
        }
        let source: String
        if workspace != nil {
            source = "DerivedData info.plist WorkspacePath"
        } else if parsed != nil {
            source = "DerivedData folder name and internal structure"
        } else {
            source = "DerivedData internal structure"
        }
        return Recognition(
            category: .xcodeDerivedData,
            projectName: projectName,
            projectPath: workspace,
            detectionSource: source,
            structureConfirmed: true
        )
    }

    private func recognizeSwiftPMBuild(_ url: URL) -> Recognition? {
        let markers = [
            "debug", "release", "artifacts", "checkouts", "workspace-state.json",
            "manifest.db", "arm64-apple-macosx", "x86_64-apple-macosx", "debug.yaml",
        ]
        let confirmed = markers.contains { fileSystem.fileExists(at: url.appendingPathComponent($0)) }
        guard confirmed else { return nil }
        let projectURL = url.deletingLastPathComponent()
        return Recognition(
            category: .swiftPMBuild,
            projectName: projectURL.lastPathComponent,
            projectPath: projectURL.path,
            detectionSource: "SwiftPM .build layout",
            structureConfirmed: true
        )
    }

    private func recognizeNodeModules(_ url: URL) -> Recognition? {
        let children = (try? fileSystem.contents(of: url)) ?? []
        let hasPackage = children.contains { $0.identity.isDirectory && !$0.name.hasPrefix(".") }
        let parent = url.deletingLastPathComponent()
        let hasManifest =
            fileSystem.fileExists(at: parent.appendingPathComponent("package.json"))
            || fileSystem.fileExists(at: parent.appendingPathComponent("package-lock.json"))
        guard hasPackage || hasManifest else { return nil }
        return Recognition(
            category: .nodeModules,
            projectName: parent.lastPathComponent,
            projectPath: parent.path,
            detectionSource: hasManifest ? "node_modules beside package.json" : "node_modules package directories",
            structureConfirmed: hasManifest
        )
    }

    private func recognizeInformational(_ url: URL, parent: URL?) -> Recognition? {
        let name = url.lastPathComponent
        let path = url.path

        if name == "Devices", parent?.lastPathComponent == "CoreSimulator" {
            return Recognition(
                category: .simulatorData,
                projectName: "Core Simulator",
                projectPath: path,
                detectionSource: "CoreSimulator/Devices",
                structureConfirmed: true
            )
        }
        if name == "Archives", parent?.lastPathComponent == "Xcode" {
            return Recognition(
                category: .xcodeArchives,
                projectName: "Xcode Archives",
                projectPath: path,
                detectionSource: "Xcode/Archives",
                structureConfirmed: true
            )
        }
        if name == ".gradle" {
            return Recognition(
                category: .gradle,
                projectName: url.deletingLastPathComponent().lastPathComponent,
                projectPath: url.deletingLastPathComponent().path,
                detectionSource: "Gradle .gradle directory",
                structureConfirmed: true
            )
        }
        if name == "Android" && (parent?.lastPathComponent == "Library" || path.contains("/Android/sdk")) {
            if fileSystem.fileExists(at: url.appendingPathComponent("sdk")) || name == "sdk" {
                return Recognition(
                    category: .androidSDK,
                    projectName: "Android SDK",
                    projectPath: path,
                    detectionSource: "Android SDK layout",
                    structureConfirmed: fileSystem.fileExists(at: url.appendingPathComponent("sdk"))
                )
            }
        }
        if name == "sdk", parent?.lastPathComponent == "Android" {
            return Recognition(
                category: .androidSDK,
                projectName: "Android SDK",
                projectPath: path,
                detectionSource: "Library/Android/sdk",
                structureConfirmed: true
            )
        }
        if name == "com.docker.docker" || (name == "Docker" && parent?.lastPathComponent == "Containers") {
            return Recognition(
                category: .docker,
                projectName: "Docker",
                projectPath: path,
                detectionSource: "Docker container data",
                structureConfirmed: true
            )
        }
        if name != ".git",
           fileSystem.fileExists(at: url.appendingPathComponent(".git"))
        {
            let gitURL = url.appendingPathComponent(".git")
            if let identity = try? fileSystem.identity(at: gitURL), identity.isRegularFile {
                return Recognition(
                    category: .gitWorktree,
                    projectName: name,
                    projectPath: path,
                    detectionSource: "Linked Git worktree (.git file)",
                    structureConfirmed: true
                )
            }
        }
        return nil
    }

    private func workspacePath(in derivedDataProject: URL) -> String? {
        let plistURL = derivedDataProject.appendingPathComponent("info.plist")
        guard fileSystem.fileExists(at: plistURL) else { return nil }
        guard let data = try? fileSystem.data(at: plistURL) else { return nil }
        guard
            let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
            let dict = object as? [String: Any]
        else {
            return nil
        }
        return dict["WorkspacePath"] as? String
    }

    public static func derivedDataFolderName(_ name: String) -> (project: String, hash: String)? {
        guard let dash = name.lastIndex(of: "-") else { return nil }
        let project = String(name[..<dash])
        let hash = String(name[name.index(after: dash)...])
        guard !project.isEmpty, hash.count >= 20, hash.count <= 32 else { return nil }
        let allowed = CharacterSet.alphanumerics
        guard hash.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return (project, hash)
    }
}
