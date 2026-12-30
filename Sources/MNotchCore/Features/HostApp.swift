import Foundation

/// The app a session runs inside, used for "jump to window" and quiet mode.
public enum HostApp: Equatable, Sendable {
    case pycharm
    /// GoLand, IntelliJ IDEA, WebStorm and the other JetBrains IDEs.
    case jetbrains(bundleId: String)
    case vscode
    case other(bundleId: String)
    case unknown

    public static let pycharmBundleIds = ["com.jetbrains.pycharm", "com.jetbrains.pycharm.ce"]
    static let jetbrainsPrefix = "com.jetbrains."
    static let jetbrainsNames = ["goland": "GoLand", "intellij": "IntelliJ IDEA", "WebStorm": "WebStorm", "PhpStorm": "PhpStorm",
                                 "rubymine": "RubyMine", "CLion": "CLion", "rider": "Rider", "rustrover": "RustRover", "datagrip": "DataGrip"]
    public static let vscodeBundleId = "com.microsoft.VSCode"

    public var displayName: String {
        switch self {
        case .pycharm: return "PyCharm"
        case .jetbrains(let bundleId):
            let product = bundleId.dropFirst(Self.jetbrainsPrefix.count).split(separator: ".").first.map(String.init) ?? bundleId
            return Self.jetbrainsNames[product] ?? product
        case .vscode: return "VS Code"
        case .other(let bundleId): return bundleId.split(separator: ".").last.map(String.init) ?? bundleId
        case .unknown: return "Terminal"
        }
    }

    public var bundleIds: [String] {
        switch self {
        case .pycharm: return Self.pycharmBundleIds
        case .vscode: return [Self.vscodeBundleId]
        case .jetbrains(let bundleId), .other(let bundleId): return [bundleId]
        case .unknown: return []
        }
    }

    static func jetbrainsBundleId(ideName: String) -> String? {
        if ideName.hasPrefix("PyCharm") { return pycharmBundleIds[0] }
        return jetbrainsNames.first { ideName.hasPrefix($0.value) }.map { jetbrainsPrefix + $0.key }
    }

    public static func detect(hints: HostHints, rootMarker: String?) -> HostApp {
        if let bundleId = hints.bundleId {
            if bundleId.hasPrefix("com.jetbrains.pycharm") { return .pycharm }
            if bundleId.hasPrefix(jetbrainsPrefix) { return .jetbrains(bundleId: bundleId) }
            if bundleId == vscodeBundleId { return .vscode }
        }
        if hints.emulator == "JetBrains-JediTerm" { return .pycharm }
        if hints.termProgram == "vscode" || hints.entrypoint?.contains("vscode") == true { return .vscode }
        if let bundleId = hints.bundleId { return .other(bundleId: bundleId) }
        switch rootMarker {
        case ".idea": return .pycharm
        case ".vscode": return .vscode
        default: return .unknown
        }
    }
}

/// Claude Code's own list of open IDE windows: one `~/.claude/ide/<port>.lock` JSON file per window, with the IDE's name and
/// its project folders. Every JetBrains terminal reports the same TERMINAL_EMULATOR, so this is what tells GoLand from PyCharm.
enum IDELock {
    static func bundleId(cwd: String, lockFolder: String = HookTarget.claude.defaultFolder() + "/ide",
                         isRunning: (Int) -> Bool = { kill(pid_t($0), 0) == 0 }) -> String? {
        let fileNames = (try? FileManager.default.contentsOfDirectory(atPath: lockFolder)) ?? []
        var best: (folderLength: Int, bundleId: String)?
        for fileName in fileNames where fileName.hasSuffix(".lock") {
            guard let data = FileManager.default.contents(atPath: lockFolder + "/" + fileName), let lock = JSONValue.decode(data),
                  let processId = lock["pid"]?.intValue, isRunning(processId),
                  let ideName = lock["ideName"]?.stringValue, let bundleId = HostApp.jetbrainsBundleId(ideName: ideName) else { continue }
            for folder in (lock["workspaceFolders"]?.arrayValue ?? []).compactMap(\.stringValue)
            where (cwd == folder || cwd.hasPrefix(folder + "/")) && folder.count > (best?.folderLength ?? 0) {
                best = (folder.count, bundleId)
            }
        }
        return best?.bundleId
    }
}

/// Finds the folder an IDE opened as its project, walking up from the session's cwd.
public enum ProjectRoot {
    public struct Result: Equatable, Sendable {
        public let path: String
        public let marker: String?
    }

    public static func markerGroups(for host: HostApp) -> [[String]] {
        switch host {
        case .pycharm, .jetbrains: return [[".idea"], [".git"]]
        case .vscode: return [[".vscode", ".git"]]
        case .other, .unknown: return [[".idea", ".vscode", ".git"]]
        }
    }

    public static func find(cwd: String, markerGroups: [[String]], home: String = NSHomeDirectory(),
                            exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> Result {
        let start = URL(fileURLWithPath: cwd).standardizedFileURL.path
        for markers in markerGroups {
            var folder = start
            while folder != "/" && folder != home && !folder.isEmpty {
                if let marker = markers.first(where: { exists(folder + "/" + $0) }) {
                    return Result(path: folder, marker: marker)
                }
                folder = (folder as NSString).deletingLastPathComponent
            }
        }
        return Result(path: start, marker: nil)
    }

    public static func resolve(cwd: String, hints: HostHints, home: String = NSHomeDirectory(),
                               exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> (HostApp, Result) {
        var host = HostApp.detect(hints: hints, rootMarker: nil)
        if host == .unknown {
            let anyMarker = find(cwd: cwd, markerGroups: markerGroups(for: .unknown), home: home, exists: exists)
            host = HostApp.detect(hints: hints, rootMarker: anyMarker.marker)
        }
        return (host, find(cwd: cwd, markerGroups: markerGroups(for: host), home: home, exists: exists))
    }
}
