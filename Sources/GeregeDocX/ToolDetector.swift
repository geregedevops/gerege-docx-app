import Foundation

/// Required + optional CLI tool-уудыг common PATH location-уудаас хайна.
/// GUI app-ийн environment нь login shell-ийн PATH-ыг inherit хийдэггүй
/// учир Homebrew location-уудыг шууд шалгах хэрэгтэй.
enum ToolDetector {
    static let searchPaths = [
        "/opt/homebrew/bin",  // Apple Silicon Homebrew
        "/usr/local/bin",     // Intel Homebrew
        "/usr/bin",
        "/bin",
    ]

    static func find(_ name: String) -> String? {
        for dir in searchPaths {
            let path = "\(dir)/\(name)"
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }

    /// Build pipeline-д хэрэглэгдэх tool-уудын жагсаалт.
    static func detectAll() -> [ToolStatus] {
        return [
            ToolStatus(name: "pandoc",     path: find("pandoc"),     required: true),
            ToolStatus(name: "python3",    path: find("python3"),    required: true),
            ToolStatus(name: "mmdc",       path: find("mmdc"),       required: false),
            ToolStatus(name: "npx",        path: find("npx"),        required: false),
            ToolStatus(name: "plantuml",   path: find("plantuml"),   required: false),
            ToolStatus(name: "pngquant",   path: find("pngquant"),   required: false),
            ToolStatus(name: "soffice",    path: find("soffice"),    required: false),
        ]
    }

    /// PATH environment-д Homebrew + system path-уудыг нэмж буцаана. Process
    /// run хийхдээ child process-д өгөх env-д ашиглана.
    static func enrichedPath(base: String? = ProcessInfo.processInfo.environment["PATH"]) -> String {
        let extras = searchPaths.joined(separator: ":")
        if let base, !base.isEmpty {
            return "\(extras):\(base)"
        }
        return extras
    }
}
