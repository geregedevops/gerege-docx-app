import Foundation

/// Build-ийн тохиргоо. UserDefaults-аар persist хийнэ.
struct BuildConfig: Equatable {
    var inputPath: String = ""
    var outputPath: String = ""
    var projectName: String = ""
    var toolkitPath: String = ""
    var generatePDF: Bool = false
    var renderDiagrams: Bool = true
}

/// Log entry-ийн зэрэг (UI-ийн өнгөөр харагдана).
enum LogLevel: String {
    case info
    case success
    case warning
    case error
}

struct LogEntry: Identifiable, Equatable {
    let id = UUID()
    let timestamp = Date()
    let level: LogLevel
    let message: String
}

/// Гадна tool-ийн бэлэн байдал.
struct ToolStatus: Identifiable {
    let id = UUID()
    let name: String
    let path: String?
    let required: Bool

    var isAvailable: Bool { path != nil }
}
