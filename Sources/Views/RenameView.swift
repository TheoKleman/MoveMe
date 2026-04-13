import SwiftUI

/// Observable state shared between PanelController and RenameView
@MainActor
class RenameViewModel: ObservableObject {
    let files: [URL]
    let destinationURL: URL
    let onRename: ([String?]) -> Void
    let onSkip: () -> Void
    let onQuickLook: () -> Void

    @Published var suggestions: [String?]?  // nil = still loading
    @Published var editedNames: [String]
    @Published var focusedIndex: Int = 0
    @Published var fieldFocused: Bool = true  // whether a text field has focus

    /// Original names at init — used to detect user edits
    let originalNames: [String]

    var isLoading: Bool { suggestions == nil }

    var headerTitle: String {
        let count = files.count
        let fm = FileManager.default
        var hasFiles = false
        var hasDirs = false
        for url in files {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir) {
                if isDir.boolValue { hasDirs = true } else { hasFiles = true }
            } else { hasFiles = true }
            if hasFiles && hasDirs { return L10n.renameHeaderMixed(count) }
        }
        if hasDirs { return L10n.renameHeaderFolder(count) }
        return L10n.renameHeaderFile(count)
    }

    var hasRenames: Bool {
        editedNames.enumerated().contains { i, name in name != originalNames[i] }
    }

    init(files: [URL],
         destinationURL: URL,
         onRename: @escaping ([String?]) -> Void,
         onSkip: @escaping () -> Void,
         onQuickLook: @escaping () -> Void) {
        self.files = files
        self.destinationURL = destinationURL
        self.onRename = onRename
        self.onSkip = onSkip
        self.onQuickLook = onQuickLook
        let names = files.map { $0.deletingPathExtension().lastPathComponent }
        self.editedNames = names
        self.originalNames = names
    }

    func applySuggestions(_ s: [String?]) {
        suggestions = s

        for (i, suggestion) in s.enumerated() where i < editedNames.count {
            if let name = suggestion {
                // Don't overwrite if the user has already edited this field
                if editedNames[i] == originalNames[i] {
                    editedNames[i] = name
                }
            }
        }
    }

    func submitRenames() {
        let renames: [String?] = editedNames.enumerated().map { i, name in
            let original = files[i].deletingPathExtension().lastPathComponent
            if name == original { return nil }
            let ext = files[i].pathExtension
            return ext.isEmpty ? name : "\(name).\(ext)"
        }
        onRename(renames)
    }

    func nextFocus() {
        if !fieldFocused {
            // Re-enter field mode from the first field
            focusedIndex = 0
            fieldFocused = true
        } else if files.count > 1 {
            focusedIndex = (focusedIndex + 1) % files.count
        }
    }

    func blurField() {
        fieldFocused = false
    }
}

// MARK: - RenameView

struct RenameView: View {
    @ObservedObject var viewModel: RenameViewModel
    @ObservedObject private var settings = SettingsStore.shared
    @State private var keyMonitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // ── Header capsule ──
            HStack(spacing: 12) {
                Image(systemName: "pencil.line")
                    .font(.title3)
                    .foregroundStyle(.blue)

                VStack(alignment: .leading, spacing: 3) {
                    Text(viewModel.headerTitle)
                        .font(.system(.body, design: .rounded, weight: .semibold))
                    Text(viewModel.files.count == 1
                         ? viewModel.files[0].lastPathComponent
                         : L10n.filesCountShort(viewModel.files.count))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()

                Button(action: { viewModel.onQuickLook() }) {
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
                // Rename inputs — always visible, pre-filled with current name.
                // Batch mode: wrap in a scroll view with a capped height so the
                // action buttons below always stay visible, no matter how many files.
                if viewModel.files.count > 1 {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(0..<viewModel.files.count, id: \.self) { index in
                                    renameRowEntry(index: index).id(index)
                                }
                            }
                            .padding(.trailing, 4)
                        }
                        .frame(maxHeight: 380)
                        .onChange(of: viewModel.focusedIndex) { newIndex in
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(newIndex, anchor: .center)
                            }
                        }
                    }
                } else {
                    renameRowEntry(index: 0)
                }

                // IA loading indicator (shown once, below all inputs)
                if viewModel.isLoading && viewModel.files.count == 1 {
                    AnimatedDotsText(
                        prefix: L10n.modelSuggestingName(SettingsStore.shared.ollamaModel),
                        font: .caption.weight(.medium)
                    )
                }

                // Action buttons
                HStack {
                    Button(action: { viewModel.onSkip() }) {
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

                    let isBatch = viewModel.files.count > 1
                    let submitDisabled = isBatch && viewModel.fieldFocused

                    Button(action: { viewModel.submitRenames() }) {
                        HStack(spacing: 6) {
                            Text(viewModel.hasRenames ? L10n.renameAndMove : L10n.moveWithoutRename)
                                .font(.subheadline)
                            Text("↵")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .tint(.accentColor)
                    .disabled(submitDisabled)
                    .opacity(submitDisabled ? 0.4 : 1)
                }
            }
            .padding(14)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 10))
            .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
        }
        .padding(.top, MovePanel.topPadding)
        .padding(.horizontal, 6)
        .frame(maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .onAppear { installKeyMonitor() }
        .onDisappear { removeKeyMonitor() }
        .onChange(of: viewModel.focusedIndex) { _ in
            if viewModel.fieldFocused {
                focusTextField(at: viewModel.focusedIndex)
            }
        }
        .onChange(of: viewModel.fieldFocused) { focused in
            if focused {
                focusTextField(at: viewModel.focusedIndex)
            }
        }
    }

    @ViewBuilder
    private func renameRowEntry(index: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            RenameRow(
                originalName: viewModel.files[index].lastPathComponent
                    .replacingOccurrences(of: ":", with: "/"),
                isDirectory: {
                    var isDir: ObjCBool = false
                    FileManager.default.fileExists(atPath: viewModel.files[index].path, isDirectory: &isDir)
                    return isDir.boolValue
                }(),
                editedName: finderBinding(for: index),
                extension_: viewModel.files[index].pathExtension,
                isFocused: viewModel.fieldFocused && viewModel.focusedIndex == index
            )

            if viewModel.isLoading && viewModel.files.count > 1 {
                AnimatedDotsText(
                    prefix: L10n.modelSuggestingName(SettingsStore.shared.ollamaModel),
                    font: .caption2
                )
                .padding(.leading, 4)
            }
        }
    }

    /// Binding that displays ":" as "/" (Finder convention) and converts back on edit
    private func finderBinding(for index: Int) -> Binding<String> {
        Binding(
            get: { viewModel.editedNames[index].replacingOccurrences(of: ":", with: "/") },
            set: { viewModel.editedNames[index] = $0.replacingOccurrences(of: "/", with: ":") }
        )
    }

    private func focusTextField(at index: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            guard let contentView = NSApp.keyWindow?.contentView else { return }
            var textFields: [NSTextField] = []
            func findTextFields(in view: NSView) {
                for subview in view.subviews {
                    if let tf = subview as? NSTextField, tf.isEditable {
                        textFields.append(tf)
                    }
                    findTextFields(in: subview)
                }
            }
            findTextFields(in: contentView)
            if index < textFields.count {
                NSApp.keyWindow?.makeFirstResponder(textFields[index])
            }
        }
    }

    // MARK: - Key Monitor

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [viewModel] event in
            // Cmd+A → select all in focused text field
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "a" {
                if let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
                    editor.selectAll(nil)
                    return nil
                }
            }

            // Esc → cancel (always available)
            if event.keyCode == 53 {
                viewModel.onSkip()
                return nil
            }

            // Enter
            if event.keyCode == 36 || event.keyCode == 76 {
                if viewModel.files.count == 1 {
                    // Single file: Enter always submits
                    viewModel.submitRenames()
                } else if viewModel.fieldFocused {
                    // Batch: blur the field — next Enter will submit
                    viewModel.blurField()
                    NSApp.keyWindow?.makeFirstResponder(nil)
                } else {
                    // Batch: submit
                    viewModel.submitRenames()
                }
                return nil
            }

            // Tab → next input (or re-enter field mode)
            if event.keyCode == 48 {
                viewModel.nextFocus()
                return nil
            }

            // Shift+Space → Quick Look
            if event.keyCode == 49 && event.modifierFlags.contains(.shift) {
                viewModel.onQuickLook()
                return nil
            }

            return event
        }
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}

// MARK: - Animated Dots

private struct AnimatedDotsText: View {
    let prefix: String
    let font: Font
    @State private var dotCount: Int = 1

    private let timer = Timer.publish(every: 0.4, on: .main, in: .common).autoconnect()

    var body: some View {
        let dots = String(repeating: ".", count: dotCount)
        let padding = String(repeating: " ", count: 3 - dotCount)

        Text("\(prefix)\(dots)\(padding)")
            .font(font)
            .foregroundStyle(.green)
            .onReceive(timer) { _ in
                dotCount = dotCount % 3 + 1
            }
    }
}

// MARK: - Rename Row

private struct RenameRow: View {
    let originalName: String
    let isDirectory: Bool
    @Binding var editedName: String
    let extension_: String
    let isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: isDirectory ? "folder.fill" : "doc.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(originalName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 0) {
                TextField("", text: $editedName)
                    .textFieldStyle(.plain)
                    .font(.system(.body, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)

                if !extension_.isEmpty {
                    Text(".\(extension_)")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .padding(.trailing, 8)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.white.opacity(isFocused ? 0.12 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isFocused ? Color.blue.opacity(0.5) : Color.white.opacity(0.1), lineWidth: 1)
            )
        }
    }
}
