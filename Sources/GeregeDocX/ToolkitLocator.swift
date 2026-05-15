import Foundation

enum ToolkitLocator {
    private static let toolkitFolderName = "gerege-doc-toolkit"

    static func defaultPath() -> String {
        candidates().first(where: containsBuildScript(at:)) ?? ""
    }

    static func resolve(_ configuredPath: String) -> String {
        let trimmed = configuredPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, containsBuildScript(at: trimmed) {
            return trimmed
        }
        return defaultPath()
    }

    private static func candidates() -> [String] {
        let fm = FileManager.default
        var paths: [String] = []

        if let resourcePath = Bundle.main.resourceURL?
            .appendingPathComponent(toolkitFolderName).path {
            paths.append(resourcePath)
        }

        if let executableURL = Bundle.main.executableURL {
            var current = executableURL.deletingLastPathComponent()
            for _ in 0..<6 {
                paths.append(current.appendingPathComponent(toolkitFolderName).path)
                current.deleteLastPathComponent()
            }
        }

        paths.append(fm.currentDirectoryPath + "/" + toolkitFolderName)
        paths.append((fm.currentDirectoryPath as NSString).deletingLastPathComponent + "/" + toolkitFolderName)
        paths.append((NSString(string: "~/Enigma/2026-05/z-Generated-Docs/\(toolkitFolderName)")).expandingTildeInPath)
        paths.append((NSString(string: "~/\(toolkitFolderName)")).expandingTildeInPath)
        paths.append("/usr/local/share/\(toolkitFolderName)")

        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }
    }

    private static func containsBuildScript(at path: String) -> Bool {
        FileManager.default.fileExists(atPath: "\(path)/scripts/build.sh")
    }
}
