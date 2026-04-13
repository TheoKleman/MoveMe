import SwiftUI

struct SettingsWindow: View {
    @EnvironmentObject var store: SettingsStore

    var body: some View {
        TabView {
            GeneralTab()
                .environmentObject(store)
                .tabItem {
                    Label(L10n.tabGeneral, systemImage: "gearshape")
                }

            FoldersTab()
                .environmentObject(store)
                .tabItem {
                    Label(L10n.tabFolders, systemImage: "folder")
                }

            AITab()
                .environmentObject(store)
                .tabItem {
                    Label(L10n.tabAI, systemImage: "brain")
                }
        }
        .id(store.language.rawValue)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - General Tab

private struct GeneralTab: View {
    @EnvironmentObject var store: SettingsStore
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // ── How it works section ──
            SettingsSection(
                icon: "arrow.right.doc.on.clipboard",
                title: L10n.howItWorks,
                description: nil
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    StepRow(number: "1", text: L10n.step1)
                    StepRow(number: "2", text: L10n.step2)
                    StepRow(number: "3", text: L10n.step3)
                    StepRow(number: "4", text: L10n.step4)
                }
            }

            Divider()

            // ── Shortcut section ──
            SettingsSection(
                icon: "keyboard",
                title: L10n.shortcutTitle,
                description: L10n.shortcutDescription
            ) {
                HStack(spacing: 6) {
                    KeyCap("Ctrl")
                    Text("+").foregroundStyle(.tertiary)
                    KeyCap("Shift")
                    Text("+").foregroundStyle(.tertiary)
                    KeyCap("S")
                }
            }

            Divider()

            // ── Launch at login ──
            SettingsSection(
                icon: "power",
                title: L10n.startupTitle,
                description: L10n.startupDescription
            ) {
                Toggle(L10n.launchAtLogin, isOn: Binding(
                    get: { store.launchAtLogin },
                    set: { store.setLaunchAtLogin($0) }
                ))
                .toggleStyle(.switch)
            }

            Divider()

            // ── Language ──
            SettingsSection(
                icon: "globe",
                title: L10n.languageTitle,
                description: L10n.languageDescription
            ) {
                Picker("", selection: $store.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(maxWidth: 200, alignment: .leading)
            }
        }
        .padding(20)
    }
}

// MARK: - Folders Tab

private struct FoldersTab: View {
    @EnvironmentObject var store: SettingsStore
    @State private var hoveredFolderID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            // Header description
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .foregroundStyle(.blue)
                    .font(.caption)
                Text(L10n.foldersHeader)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.blue.opacity(0.05))

            // Folder list
            ScrollView {
                VStack(spacing: 10) {
                    ForEach($store.folders) { $folder in
                        FolderCard(folder: $folder, isHovered: hoveredFolderID == folder.id) {
                            withAnimation(.easeOut(duration: 0.2)) {
                                store.removeFolder(id: folder.id)
                            }
                        }
                        .onHover { isHovered in
                            hoveredFolderID = isHovered ? folder.id : nil
                        }
                    }

                    Button(action: addFolder) {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.blue)
                            Text(L10n.addFolder)
                                .font(.system(.body, design: .rounded, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                                .foregroundStyle(.quaternary)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }

            // Bottom bar
            if !store.folders.isEmpty {
                Divider()
                HStack {
                    Spacer()
                    Text(L10n.folderCount(store.folders.count))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = L10n.openPanelMessage
        panel.prompt = L10n.openPanelPrompt

        if panel.runModal() == .OK, let url = panel.url {
            withAnimation(.easeOut(duration: 0.2)) {
                store.addFolder(url: url)
            }
        }
    }
}

// MARK: - AI Tab

private struct AITab: View {
    @EnvironmentObject var store: SettingsStore

    enum ValidationState {
        case idle
        case checking
        case success
        case error(String)
    }

    @State private var validation: ValidationState = .idle

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsSection(
                icon: "brain",
                title: L10n.aiTitle,
                description: L10n.aiDescription
            ) {
                VStack(alignment: .leading, spacing: 12) {
                    // Model input
                    HStack(spacing: 8) {
                        TextField("ex: gemma2:9b, mistral:7b", text: $store.ollamaModel)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.body, design: .monospaced))
                            .onChange(of: store.ollamaModel) { _ in
                                // Reset validation when user types
                                if case .error = validation { validation = .idle }
                                if case .success = validation { validation = .idle }
                            }

                        Button(action: saveModel) {
                            switch validation {
                            case .idle:
                                Text(L10n.save)
                            case .checking:
                                ProgressView()
                                    .controlSize(.small)
                            case .success:
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            case .error:
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.red)
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(validationInProgress)
                    }

                    // Validation feedback
                    if case .error(let message) = validation {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    // Install links
                    HStack(spacing: 16) {
                        Button(action: {
                            NSWorkspace.shared.open(URL(string: "https://ollama.com/download")!)
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down.circle")
                                Text(L10n.installOllama)
                            }
                            .font(.caption)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.blue)

                        Button(action: {
                            NSWorkspace.shared.open(URL(string: "https://ollama.com/library")!)
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "books.vertical")
                                Text(L10n.browseModels)
                            }
                            .font(.caption)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.blue)
                    }
                }
            }

            Divider()

            SettingsSection(
                icon: "info.circle",
                title: L10n.aiHowTitle,
                description: nil
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    StepRow(number: "1", text: L10n.aiStep1)
                    StepRow(number: "2", text: L10n.aiStep2)
                    StepRow(number: "3", text: L10n.aiStep3)
                    StepRow(number: "4", text: L10n.aiStep4)
                }
            }
        }
        .padding(20)
    }

    private var validationInProgress: Bool {
        if case .checking = validation { return true }
        return false
    }

    private func saveModel() {
        let model = store.ollamaModel.trimmingCharacters(in: .whitespaces)
        guard !model.isEmpty else {
            withAnimation { validation = .error(L10n.enterModelName) }
            return
        }

        withAnimation { validation = .checking }

        Task {
            // 1. Check Ollama is running
            let available = await OllamaService.shared.isAvailable()
            guard available else {
                await MainActor.run {
                    withAnimation { validation = .error(L10n.ollamaNotRunning) }
                }
                return
            }

            // 2. Test the model with a tiny prompt
            do {
                _ = try await OllamaService.shared.generate(
                    prompt: "Say OK", model: model, numPredict: 5, timeout: 15
                )
                await MainActor.run {
                    UserDefaults.standard.set(model, forKey: "ollamaModel")
                    withAnimation { validation = .success }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        withAnimation {
                            if case .success = validation { validation = .idle }
                        }
                    }
                }
            } catch let error as OllamaError {
                await MainActor.run {
                    withAnimation { validation = .error(error.localizedDescription) }
                }
            } catch {
                await MainActor.run {
                    withAnimation { validation = .error(L10n.errorMessage(error.localizedDescription)) }
                }
            }
        }
    }
}

// MARK: - Reusable Components

private struct SettingsSection<Content: View>: View {
    let icon: String
    let title: String
    let description: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(.blue)
                Text(title)
                    .font(.system(.headline, design: .rounded))
            }

            if let description {
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            content
        }
    }
}

private struct KeyCap: View {
    let label: String

    init(_ label: String) {
        self.label = label
    }

    var body: some View {
        Text(label)
            .font(.system(.caption, design: .monospaced, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(.white.opacity(0.15), lineWidth: 1)
            )
    }
}

private struct StepRow: View {
    let number: String
    let text: String

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(number)
                .font(.system(.caption, design: .rounded, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(.blue.opacity(0.7)))

            Text(text)
                .font(.system(.callout, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Folder Card

private struct FolderCard: View {
    @Binding var folder: DestinationFolder
    var isHovered: Bool
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder.fill")
                .font(.title3)
                .foregroundStyle(.blue)

            VStack(alignment: .leading, spacing: 1) {
                Text(folder.name)
                    .font(.system(.body, design: .rounded, weight: .semibold))
                Text(shortenedPath(folder.path))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer()

            if isHovered {
                Button(action: onDelete) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
                .help(L10n.removeFolderTooltip)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(.white.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(.white.opacity(isHovered ? 0.12 : 0.06), lineWidth: 1)
        )
    }

    private func shortenedPath(_ path: String) -> String {
        path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }
}
