import SwiftUI

struct MovePanel: View {
    static var topPadding: CGFloat {
        let safeTop = NSScreen.main?.safeAreaInsets.top ?? 0
        return safeTop > 0 ? safeTop + 8 : 18
    }

    let files: [URL]
    let folders: [DestinationFolder]
    let onMove: (URL) -> Void
    let onDismiss: () -> Void
    let onQuickLook: () -> Void

    @ObservedObject private var settings = SettingsStore.shared
    @State private var selectedRootID: UUID = UUID()
    @State private var selectedSubfolder: String = ""
    @State private var isPicking = true
    @State private var hasConfirmedOnce = false
    @State private var isMoving = false
    @State private var tabMonitor: Any?

    private enum ItemKind { case file, folder, mixed }

    private var itemKind: ItemKind {
        let fm = FileManager.default
        var hasFiles = false
        var hasDirs = false
        for url in files {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir) {
                if isDir.boolValue { hasDirs = true } else { hasFiles = true }
            } else {
                hasFiles = true
            }
            if hasFiles && hasDirs { return .mixed }
        }
        return hasDirs ? .folder : .file
    }

    private var headerTitle: String {
        let count = files.count
        switch itemKind {
        case .file:   return L10n.moveHeaderFile(count)
        case .folder: return L10n.moveHeaderFolder(count)
        case .mixed:  return L10n.moveHeaderMixed(count)
        }
    }

    private var filesSummary: String {
        let names = files.map { $0.lastPathComponent }
        if names.count == 1 {
            return names[0]
        } else if names.count <= 3 {
            return names.joined(separator: ", ")
        } else {
            let first3 = names.prefix(3).joined(separator: ", ")
            return L10n.moreItems(first3, count: names.count)
        }
    }

    private var selectedRoot: DestinationFolder? {
        folders.first { $0.id == selectedRootID }
    }

    private var destinationURL: URL {
        guard let root = selectedRoot else {
            return folders.first?.url ?? URL(fileURLWithPath: "/")
        }
        return selectedSubfolder.isEmpty
            ? root.url
            : root.url.appendingPathComponent(selectedSubfolder)
    }

    private var displayName: String {
        if selectedSubfolder.isEmpty {
            return selectedRoot?.name ?? ""
        }
        return selectedSubfolder.components(separatedBy: "/").last ?? selectedSubfolder
    }

    private var relativePath: String {
        guard let root = selectedRoot else { return "" }
        if selectedSubfolder.isEmpty { return root.name }
        return "\(root.name)/\(selectedSubfolder)"
    }

    private var selectedFolderTagColor: Color {
        Color.finderTag(for: destinationURL) ?? .secondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // ── Header capsule ──
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: files.first?.path ?? ""))
                    .resizable()
                    .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 3) {
                    Text(headerTitle)
                        .font(.system(.body, design: .rounded, weight: .semibold))
                    Text(filesSummary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()

                Button(action: onQuickLook) {
                    HStack(spacing: 4) {
                        Text(L10n.examine)
                            .font(.caption)
                        Text("⇧ espace")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 3))
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            .background(Color.black, in: Capsule())
            .shadow(color: .black.opacity(0.4), radius: 8, y: 4)

            // ── Content panel ──
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.destinationFolder)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if isPicking {
                    // Picker active
                    PathPickerInputView(
                        selectedRootID: $selectedRootID,
                        selectedSubfolder: $selectedSubfolder,
                        folders: folders,
                        startInSearchMode: !hasConfirmedOnce,
                        onExit: { isPicking = false; hasConfirmedOnce = true },
                        onCancel: { onDismiss() }
                    )
                } else {
                    // Destination confirmed — show summary + action buttons
                    Button(action: { isPicking = true }) {
                        HStack(spacing: 10) {
                            Image(systemName: "folder.fill")
                                .font(.caption)
                                .foregroundStyle(selectedFolderTagColor)
                            Text(displayName)
                                .font(.system(.body, design: .monospaced))
                                .lineLimit(1)
                            Spacer()
                            Text("Tab")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)

                    // Path preview
                    HStack(spacing: 6) {
                        Image(systemName: "folder.fill")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                        Text(relativePath)
                            .font(.system(.subheadline, design: .monospaced, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    // Action buttons
                    HStack {
                        Button(action: { onDismiss() }) {
                            HStack(spacing: 6) {
                                Text(L10n.cancel)
                                    .font(.subheadline)
                                Text("Esc")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .keyboardShortcut(.cancelAction)

                        Spacer()

                        Button(action: { isMoving = true; onMove(destinationURL) }) {
                            HStack(spacing: 6) {
                                if isMoving {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                                Text(L10n.move)
                                    .font(.subheadline)
                                if !isMoving {
                                    Text("↵")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(Color.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 4))
                                }
                            }
                        }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .tint(.accentColor)
                        .disabled(isMoving)
                    }
                }
            }
            .padding(14)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 10))
            .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
        }
        .padding(.top, Self.topPadding)
        .padding(.horizontal, 6)
        .frame(maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .onAppear {
            if let first = folders.first {
                selectedRootID = first.id
                selectedSubfolder = ""
            }
            installTabMonitor()
        }
        .onDisappear {
            removeTabMonitor()
        }
    }

    // MARK: - Tab Monitor

    private func installTabMonitor() {
        removeTabMonitor()
        tabMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Tab reopens picker when in confirmation state
            if event.keyCode == 48 && !isPicking {
                isPicking = true
                return nil
            }
            // Shift+Space → Quick Look
            if event.keyCode == 49 && event.modifierFlags.contains(.shift) {
                onQuickLook()
                return nil
            }
            return event
        }
    }

    private func removeTabMonitor() {
        if let monitor = tabMonitor {
            NSEvent.removeMonitor(monitor)
            tabMonitor = nil
        }
    }
}
