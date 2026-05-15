import Foundation

/// gerege-doc-toolkit-ийн `scripts/build.sh`-г Process-ээр wrap хийдэг service.
/// Streaming log-ыг @Published log array-руу шилжүүлнэ.
@MainActor
final class BuildService: ObservableObject {
    @Published private(set) var log: [LogEntry] = []
    @Published private(set) var isBuilding = false
    @Published private(set) var lastOutputDir: String?
    @Published private(set) var lastExitCode: Int32?

    /// Build хийнэ. config validation, process launch, log streaming.
    func build(_ config: BuildConfig) async {
        guard !isBuilding else { return }
        isBuilding = true
        defer { isBuilding = false }
        lastOutputDir = nil
        lastExitCode = nil

        log.removeAll()
        appendLog("Гэрэгэ DocX build эхэллээ", .info)

        // ─── Validation ─────────────────────────────────────────────────
        if config.inputPath.isEmpty {
            appendLog("Input markdown эсвэл фолдер сонгоогүй байна.", .error)
            return
        }
        guard FileManager.default.fileExists(atPath: config.inputPath) else {
            appendLog("Input олдсонгүй: \(config.inputPath)", .error)
            return
        }
        let toolkitPath = ToolkitLocator.resolve(config.toolkitPath)
        if toolkitPath.isEmpty {
            appendLog("gerege-doc-toolkit олдсонгүй. Дотоод toolkit эсвэл custom path тохируулна уу.", .error)
            return
        }
        let scriptPath = "\(toolkitPath)/scripts/build.sh"
        guard FileManager.default.fileExists(atPath: scriptPath) else {
            appendLog("Build script олдсонгүй: \(scriptPath)", .error)
            return
        }

        // ─── Build args ──────────────────────────────────────────────────
        var args: [String] = ["bash", scriptPath]
        if !config.projectName.isEmpty {
            args.append("--project")
            args.append(config.projectName)
        }
        if config.generatePDF {
            args.append("--pdf")
        }
        if !config.renderDiagrams {
            args.append("--no-diagrams")
        }
        if !config.outputPath.isEmpty {
            args.append("-o")
            args.append(config.outputPath)
        }
        args.append(config.inputPath)

        appendLog("Toolkit: \(toolkitPath)", .info)
        appendLog("Run: \(args.joined(separator: " "))", .info)

        // ─── Process launch ─────────────────────────────────────────────
        let code = await runProcess(executable: "/usr/bin/env", arguments: args)
        lastExitCode = code
        if code == 0 {
            appendLog("Build амжилттай (exit 0)", .success)
            if !config.outputPath.isEmpty {
                lastOutputDir = config.outputPath
            }
        } else {
            appendLog("Build алдсан (exit \(code))", .error)
        }
    }

    /// Process-ыг async-аар ажиллуулах. stdout/stderr streaming.
    private func runProcess(executable: String, arguments: [String]) async -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        var env = ProcessInfo.processInfo.environment
        env["PATH"] = ToolDetector.enrichedPath()
        env["LC_ALL"] = "en_US.UTF-8"
        env["LANG"] = "en_US.UTF-8"
        process.environment = env

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        let handle = pipe.fileHandleForReading
        handle.readabilityHandler = { [weak self] fh in
            let data = fh.availableData
            guard !data.isEmpty, let s = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor [weak self] in
                self?.ingestStreamChunk(s)
            }
        }

        do {
            try process.run()
        } catch {
            appendLog("Process эхлүүлэхэд алдаа: \(error)", .error)
            return -1
        }

        return await withCheckedContinuation { (cont: CheckedContinuation<Int32, Never>) in
            process.terminationHandler = { proc in
                handle.readabilityHandler = nil
                // Drain any remaining bytes
                let rest = handle.readDataToEndOfFile()
                if !rest.isEmpty, let s = String(data: rest, encoding: .utf8) {
                    Task { @MainActor [weak self] in
                        self?.ingestStreamChunk(s)
                    }
                }
                cont.resume(returning: proc.terminationStatus)
            }
        }
    }

    private func ingestStreamChunk(_ chunk: String) {
        for raw in chunk.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.isEmpty { continue }
            let level: LogLevel
            if line.hasPrefix("✓") {
                level = .success
            } else if line.hasPrefix("⚠") {
                level = .warning
            } else if line.hasPrefix("✗") || line.hasPrefix("Error") {
                level = .error
            } else {
                level = .info
            }
            appendLog(line, level)
        }
    }

    func appendLog(_ msg: String, _ level: LogLevel = .info) {
        log.append(LogEntry(level: level, message: msg))
    }
}
