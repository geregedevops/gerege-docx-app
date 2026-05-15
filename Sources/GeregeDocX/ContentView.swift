import SwiftUI
import AppKit

struct ContentView: View {
    @StateObject private var builder = BuildService()
    @State private var config = BuildConfig()
    @State private var toolStatus: [ToolStatus] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            settingsCard
            toolStatusRow
            Divider()
            logView
            footer
        }
        .padding(20)
        .background(Color(nsColor: .controlBackgroundColor))
        .onAppear {
            loadDefaults()
            refreshToolStatus()
        }
    }

    // ─────────────────────────────────────────────────────────────────────
    // Header
    // ─────────────────────────────────────────────────────────────────────

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Gerege DocX")
                    .font(.system(size: 26, weight: .semibold))
                Text("Markdown → Гэрэгэ template DOCX generator")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    // ─────────────────────────────────────────────────────────────────────
    // Settings
    // ─────────────────────────────────────────────────────────────────────

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            field(label: "Input",
                  text: $config.inputPath,
                  placeholder: ".md file эсвэл фолдер",
                  action: chooseInput,
                  buttonLabel: "Choose…")

            field(label: "Output",
                  text: $config.outputPath,
                  placeholder: "Output directory",
                  action: chooseOutput,
                  buttonLabel: "Choose…")

            field(label: "Project",
                  text: $config.projectName,
                  placeholder: "Header дээр гарах project name")

            field(label: "Toolkit",
                  text: $config.toolkitPath,
                  placeholder: "gerege-doc-toolkit фолдерийн зам",
                  action: chooseToolkit,
                  buttonLabel: "Choose…")

            HStack(spacing: 14) {
                Toggle("Render diagrams (mermaid / plantuml)",
                       isOn: $config.renderDiagrams)
                Toggle("Also generate PDF (LibreOffice)",
                       isOn: $config.generatePDF)
            }
            .toggleStyle(.checkbox)
            .padding(.top, 4)
        }
        .padding(14)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func field(label: String,
                       text: Binding<String>,
                       placeholder: String,
                       action: (() -> Void)? = nil,
                       buttonLabel: String? = nil) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .frame(width: 70, alignment: .trailing)
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
            if let action, let buttonLabel {
                Button(buttonLabel, action: action)
            }
        }
    }

    // ─────────────────────────────────────────────────────────────────────
    // Tool status row
    // ─────────────────────────────────────────────────────────────────────

    private var toolStatusRow: some View {
        HStack(spacing: 14) {
            ForEach(toolStatus) { tool in
                HStack(spacing: 4) {
                    Image(systemName: tool.isAvailable ? "checkmark.circle.fill" : "xmark.circle")
                        .foregroundStyle(iconColor(for: tool))
                    Text(tool.name)
                        .font(.callout)
                        .foregroundStyle(labelColor(for: tool))
                }
                .help(tool.path ?? "not found")
            }
            Spacer()
            Button("Refresh") { refreshToolStatus() }
                .controlSize(.small)
        }
        .padding(.horizontal, 4)
    }

    private func iconColor(for tool: ToolStatus) -> Color {
        if tool.isAvailable { return .green }
        return tool.required ? .red : .secondary
    }

    private func labelColor(for tool: ToolStatus) -> Color {
        if tool.isAvailable { return .primary }
        return tool.required ? .red : .secondary
    }

    // ─────────────────────────────────────────────────────────────────────
    // Log
    // ─────────────────────────────────────────────────────────────────────

    private var logView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(builder.log) { entry in
                        Text(entry.message)
                            .font(.system(.callout, design: .monospaced))
                            .foregroundStyle(color(for: entry.level))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(entry.id)
                    }
                    if builder.log.isEmpty {
                        Text("Build log энд гарна.")
                            .font(.callout)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 30)
                    }
                }
                .padding(10)
            }
            .frame(minHeight: 220)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .onChange(of: builder.log) { _, newLog in
                if let last = newLog.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }

    private func color(for level: LogLevel) -> Color {
        switch level {
        case .info:    return .primary
        case .success: return .green
        case .warning: return .orange
        case .error:   return .red
        }
    }

    // ─────────────────────────────────────────────────────────────────────
    // Footer
    // ─────────────────────────────────────────────────────────────────────

    private var footer: some View {
        HStack(spacing: 12) {
            Button {
                Task { await runBuild() }
            } label: {
                if builder.isBuilding {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Building…")
                    }
                } else {
                    Text("Build")
                }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.return)
            .disabled(builder.isBuilding || !canBuild)

            if let code = builder.lastExitCode {
                Text("exit \(code)")
                    .font(.caption)
                    .foregroundStyle(code == 0 ? .green : .red)
            }

            Spacer()

            if let dir = builder.lastOutputDir {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: dir)])
                }
            }
        }
    }

    private var canBuild: Bool {
        !config.inputPath.isEmpty && !ToolkitLocator.resolve(config.toolkitPath).isEmpty
    }

    // ─────────────────────────────────────────────────────────────────────
    // Actions
    // ─────────────────────────────────────────────────────────────────────

    private func runBuild() async {
        saveDefaults()
        await builder.build(config)
    }

    private func chooseInput() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = "Markdown файл эсвэл фолдер сонгоно"
        if panel.runModal() == .OK, let url = panel.url {
            config.inputPath = url.path
        }
    }

    private func chooseOutput() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = "Output фолдер сонгоно"
        if panel.runModal() == .OK, let url = panel.url {
            config.outputPath = url.path
        }
    }

    private func chooseToolkit() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = "gerege-doc-toolkit фолдер сонгоно"
        if panel.runModal() == .OK, let url = panel.url {
            config.toolkitPath = url.path
        }
    }

    private func refreshToolStatus() {
        toolStatus = ToolDetector.detectAll()
    }

    // ─────────────────────────────────────────────────────────────────────
    // Persistence
    // ─────────────────────────────────────────────────────────────────────

    private func loadDefaults() {
        let d = UserDefaults.standard
        config.inputPath = d.string(forKey: "inputPath") ?? ""
        config.outputPath = d.string(forKey: "outputPath") ?? ""
        config.projectName = d.string(forKey: "projectName") ?? ""
        config.toolkitPath = d.string(forKey: "toolkitPath") ?? ToolkitLocator.defaultPath()
        config.generatePDF = d.bool(forKey: "generatePDF")
        if d.object(forKey: "renderDiagrams") != nil {
            config.renderDiagrams = d.bool(forKey: "renderDiagrams")
        }
    }

    private func saveDefaults() {
        let d = UserDefaults.standard
        d.set(config.inputPath, forKey: "inputPath")
        d.set(config.outputPath, forKey: "outputPath")
        d.set(config.projectName, forKey: "projectName")
        d.set(config.toolkitPath, forKey: "toolkitPath")
        d.set(config.generatePDF, forKey: "generatePDF")
        d.set(config.renderDiagrams, forKey: "renderDiagrams")
    }

}

#Preview {
    ContentView()
}
