import AppKit
import DevSpaceCore
import Foundation

struct LaunchOptions: Sendable {
    var isDemo: Bool
    var openPath: String?
    var appearance: NSAppearance.Name?
    var errorMessage: String?

    static func parse(_ arguments: [String] = CommandLine.arguments) -> LaunchOptions {
        var options = LaunchOptions(isDemo: arguments.contains("--demo"), openPath: nil, appearance: nil, errorMessage: nil)
        if let index = arguments.firstIndex(of: "--appearance"), arguments.indices.contains(index + 1) {
            switch arguments[index + 1] {
            case "light":
                options.appearance = .aqua
            case "dark":
                options.appearance = .darkAqua
            default:
                options.errorMessage = "Use --appearance light or --appearance dark."
            }
        }
        if let index = arguments.firstIndex(of: "--open") {
            guard arguments.indices.contains(index + 1) else {
                options.errorMessage = "Use --open with a temporary fixture path."
                return options
            }
            options.openPath = arguments[index + 1]
        } else if let combined = arguments.first(where: { $0.hasPrefix("--open=") }) {
            options.openPath = String(combined.dropFirst("--open=".count))
        }
        if options.isDemo, options.openPath != nil {
            options.errorMessage = "Demo mode cannot open a real folder."
            options.openPath = nil
        }
        return options
    }

    static func validatedOpenRoot(_ path: String) -> Result<ScanRoot, LaunchOpenError> {
        let resolved = PathSafety.realPath(path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved, isDirectory: &isDirectory), isDirectory.boolValue else {
            return .failure(.missing(resolved))
        }
        let home = PathSafety.realPath(FileManager.default.homeDirectoryForCurrentUser.path)
        if resolved == home || PathSafety.isInside(resolved, root: home) {
            return .failure(.refusesHome)
        }
        return .success(ScanRoot(path: resolved, kind: .userSelected))
    }
}

enum LaunchOpenError: Error {
    case missing(String)
    case refusesHome

    var message: String {
        switch self {
        case .missing(let path):
            "Cannot open \(path). Choose an existing temporary fixture folder."
        case .refusesHome:
            "--open refuses the home folder and paths inside it. Use a temporary fixture such as /tmp/devspace-fixture."
        }
    }
}
