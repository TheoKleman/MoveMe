import AppKit
import SwiftUI

/// Shared object that SwiftUI views use to report height changes back to the panel
class PanelSizer: ObservableObject {
    var onHeightChange: ((CGFloat) -> Void)?
    private var lastHeight: CGFloat = 0

    func report(_ height: CGFloat) {
        guard abs(height - lastHeight) > 1 else { return }
        lastHeight = height
        onHeightChange?(height)
    }
}

/// PreferenceKey for propagating view height
private struct ViewHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// View modifier that reports height changes via PanelSizer
struct ReportHeight: ViewModifier {
    @ObservedObject var sizer: PanelSizer

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: ViewHeightKey.self, value: geo.size.height)
                }
            )
            .onPreferenceChange(ViewHeightKey.self) { height in
                sizer.report(height)
            }
    }
}

@MainActor
class PanelController {
    static let shared = PanelController()

    private var panel: SuggestionPanel?
    private let panelWidth: CGFloat = 520
    private var currentSizer: PanelSizer?

    private var toastPanel: SuggestionPanel?
    private var keyMonitor: Any?

    /// Configures an NSHostingView with a transparent background
    private func configureHostingBackground(_ hostingView: NSView) {
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
    }

    /// Fixed panel height — content is top-aligned, no resize needed
    private let panelHeight: CGFloat = 600

    // MARK: - Show Move Panel

    func showMovePanel(for files: [URL]) {
        dismiss()

        let folders = SettingsStore.shared.folders
        guard !folders.isEmpty else {
            let alert = NSAlert()
            alert.messageText = "MoveMe"
            alert.informativeText = "Aucun dossier de destination configuré. Ouvrez les Préférences pour en ajouter."
            alert.alertStyle = .informational
            alert.addButton(withTitle: "OK")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            return
        }

        guard let screen = NSScreen.main else { return }

        let view = MovePanel(
            files: files,
            folders: folders,
            onMove: { [weak self] destinationURL in
                self?.performMove(files: files, destinationURL: destinationURL)
            },
            onDismiss: { [weak self] in
                self?.dismiss()
            },
            onQuickLook: {
                QuickLookHelper.shared.toggle(for: files)
            }
        )

        let hostingView = NSHostingView(rootView: view)
        hostingView.frame.size.width = panelWidth
        configureHostingBackground(hostingView)

        // Fixed-size panel anchored to top of screen — content is top-aligned
        let frame = NSRect(
            x: screen.frame.midX - (panelWidth / 2),
            y: screen.frame.maxY - panelHeight,
            width: panelWidth,
            height: panelHeight
        )

        let newPanel = SuggestionPanel(contentRect: frame)
        newPanel.contentView = hostingView

        // Fade in (no slide — panel is fixed)
        newPanel.alphaValue = 0
        newPanel.makeKeyAndOrderFront(nil)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            newPanel.animator().alphaValue = 1
        }

        self.panel = newPanel

        // Focus the picker text field
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            self.focusFirstTextField(in: newPanel)
        }
    }

    // MARK: - Perform Move

    private func performMove(files: [URL], destinationURL: URL) {
        // Check Ollama BEFORE moving — if available, show rename panel first
        Task { @MainActor in
            let ollamaAvailable = await OllamaService.shared.isAvailable()

            if ollamaAvailable {
                // Don't move yet — show rename panel, analyze, then move+rename on confirm
                showRenamePanel(files: files, destinationURL: destinationURL)
            } else {
                // No Ollama — move immediately
                dismiss()
                let moves = executeMove(files: files, destinationURL: destinationURL)
                guard !moves.isEmpty else { return }
                let action = UndoableAction(moves: moves)
                ActionUndoManager.shared.registerAction(action)
                showUndoToast()
            }
        }
    }

    /// Actually moves files and returns successful moves. Shows error alert if any fail.
    private func executeMove(files: [URL], destinationURL: URL, renames: [String?]? = nil) -> [(sourceURL: URL, destinationURL: URL)] {
        var moves: [(sourceURL: URL, destinationURL: URL)] = []
        var errors: [String] = []

        for (i, file) in files.enumerated() {
            do {
                let newName = renames.flatMap { i < $0.count ? $0[i] : nil }
                let actual: URL
                if let newName {
                    actual = try FileMoverService.moveAndRename(file, to: destinationURL, newName: newName, playSound: moves.isEmpty)
                } else {
                    actual = try FileMoverService.move(file, to: destinationURL, playSound: moves.isEmpty)
                }
                moves.append((sourceURL: file, destinationURL: actual))
            } catch {
                errors.append("\(file.lastPathComponent): \(error.localizedDescription)")
            }
        }

        if !errors.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Erreur de déplacement"
            alert.informativeText = errors.joined(separator: "\n")
            alert.alertStyle = .critical
            alert.runModal()
        }

        return moves
    }

    // MARK: - Rename Panel

    private var renameViewModel: RenameViewModel?

    private func showRenamePanel(files: [URL], destinationURL: URL) {
        // Close the MovePanel first
        dismiss()
        NSApp.activate(ignoringOtherApps: true)

        guard let screen = NSScreen.main else {
            // Fallback: move without rename
            dismiss()
            let moves = executeMove(files: files, destinationURL: destinationURL)
            guard !moves.isEmpty else { return }
            let action = UndoableAction(moves: moves)
            ActionUndoManager.shared.registerAction(action)
            showUndoToast()
            return
        }

        let vm = RenameViewModel(
            files: files,
            destinationURL: destinationURL,
            onRename: { [weak self] renames in
                self?.confirmMoveAndRename(files: files, destinationURL: destinationURL, renames: renames)
            },
            onSkip: { [weak self] in
                self?.dismiss()
                self?.renameViewModel = nil
            },
            onQuickLook: {
                QuickLookHelper.shared.toggle(for: files)
            }
        )
        renameViewModel = vm

        let view = RenameView(viewModel: vm)
        let hostingView = NSHostingView(rootView: view)
        hostingView.frame.size.width = panelWidth
        configureHostingBackground(hostingView)

        let frame = NSRect(
            x: screen.frame.midX - (panelWidth / 2),
            y: screen.frame.maxY - panelHeight,
            width: panelWidth,
            height: panelHeight
        )

        let newPanel = SuggestionPanel(contentRect: frame)
        newPanel.contentView = hostingView
        newPanel.alphaValue = 0
        newPanel.makeKeyAndOrderFront(nil)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            newPanel.animator().alphaValue = 1
        }

        self.panel = newPanel

        // Focus the first text field
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            self.focusFirstTextField(in: newPanel)
        }

        // Launch Ollama analysis on source files (not yet moved)
        let model = SettingsStore.shared.ollamaModel

        Task { @MainActor in
            let suggestions = await NamingAnalyzer.shared.suggestNames(
                for: files, inFolder: destinationURL, model: model
            )
            vm.applySuggestions(suggestions)
        }
    }

    /// User confirmed rename — move + rename in one shot
    private func confirmMoveAndRename(files: [URL], destinationURL: URL, renames: [String?]) {
        dismiss()
        renameViewModel = nil

        let moves = executeMove(files: files, destinationURL: destinationURL, renames: renames)
        guard !moves.isEmpty else { return }

        let action = UndoableAction(moves: moves)
        ActionUndoManager.shared.registerAction(action)
        showUndoToast()
    }

    // MARK: - Undo Toast

    func showUndoToast() {
        dismissUndoToast()

        guard let screen = NSScreen.main else { return }

        let view = UndoToastView(undoManager: ActionUndoManager.shared)
        let hostingView = NSHostingView(rootView: view)
        hostingView.frame.size = hostingView.fittingSize

        let safeTop = screen.safeAreaInsets.top
        let toastY = screen.frame.maxY - safeTop - hostingView.fittingSize.height - 8
        let frame = NSRect(
            x: screen.frame.midX - (hostingView.fittingSize.width / 2),
            y: toastY,
            width: hostingView.fittingSize.width,
            height: hostingView.fittingSize.height
        )

        let toast = SuggestionPanel(contentRect: frame)
        toast.contentView = hostingView
        toast.alphaValue = 0
        toast.makeKeyAndOrderFront(nil)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            toast.animator().alphaValue = 1
        }

        toastPanel = toast
        installKeyMonitor()
    }

    func dismissUndoToast() {
        removeKeyMonitor()

        guard let toast = toastPanel else { return }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            toast.animator().alphaValue = 0
        }, completionHandler: { [weak toast] in
            toast?.close()
        })

        toastPanel = nil
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "z" {
                ActionUndoManager.shared.performUndo()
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

    // MARK: - Focus Helper

    private func focusFirstTextField(in panel: SuggestionPanel) {
        guard let contentView = panel.contentView else { return }
        func find(in view: NSView) -> NSTextField? {
            for subview in view.subviews {
                if let tf = subview as? NSTextField, tf.isEditable { return tf }
                if let found = find(in: subview) { return found }
            }
            return nil
        }
        if let tf = find(in: contentView) {
            panel.makeFirstResponder(tf)
        }
    }

    // MARK: - Dismiss

    func dismiss() {
        guard let existing = panel, let screen = NSScreen.main else {
            panel?.close()
            panel = nil
            return
        }

        let currentFrame = existing.frame
        let hideFrame = NSRect(x: currentFrame.origin.x, y: screen.frame.maxY, width: currentFrame.width, height: currentFrame.height)

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            existing.animator().alphaValue = 0
            existing.animator().setFrame(hideFrame, display: true)
        }, completionHandler: { [weak existing] in
            existing?.close()
        })

        panel = nil
        QuickLookHelper.shared.dismiss()
    }
}
