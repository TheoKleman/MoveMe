import AppKit
import SwiftUI

/// NSViewRepresentable wrapping NSTextField for terminal-like key interception.
/// Intercepts Tab, Escape, Enter, arrows, and segment-delete that SwiftUI TextField cannot handle.
struct PathTextField: NSViewRepresentable {
    @Binding var text: String
    /// Bump this counter from the parent to trigger a select-all on the next update pass.
    var selectAllTrigger: Int = 0
    /// Bump this counter to collapse the caret at the very end of the current text.
    var caretToEndTrigger: Int = 0
    /// When false, the blinking insertion point is hidden (e.g. when focus is conceptually in the dropdown).
    var caretVisible: Bool = true
    var onTab: () -> Void
    var onEscape: () -> Void
    var onArrowUp: () -> Bool     // returns true if consumed (dropdown nav), false for cursor move
    var onArrowDown: () -> Bool   // returns true if consumed (dropdown nav), false for cursor move
    var onArrowLeft: () -> Bool   // returns true if consumed (folder nav), false for cursor move
    var onArrowRight: () -> Bool  // returns true if consumed (folder nav), false for cursor move
    var onReturn: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.stringValue = text
        field.delegate = context.coordinator
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .monospacedSystemFont(ofSize: 15, weight: .regular)
        field.textColor = .white
        field.placeholderString = L10n.searchPlaceholder
        field.placeholderAttributedString = NSAttributedString(
            string: L10n.searchPlaceholder,
            attributes: [
                .foregroundColor: NSColor.white.withAlphaComponent(0.5),
                .font: NSFont.monospacedSystemFont(ofSize: 15, weight: .regular)
            ]
        )
        field.cell?.lineBreakMode = .byTruncatingTail
        field.maximumNumberOfLines = 1

        // Monitor for Cmd+A (doesn't reach doCommandBy in nonactivating panels)
        context.coordinator.keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.contains(.command) else { return event }
            if event.charactersIgnoringModifiers == "a" {
                if let editor = field.currentEditor() as? NSTextView {
                    editor.selectAll(nil)
                }
                return nil
            }
            return event
        }

        // Auto-focus + select last segment
        DispatchQueue.main.async {
            field.window?.makeFirstResponder(field)
            Self.selectLastSegment(in: field)
        }

        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        // Keep placeholder in sync with current language
        let placeholder = L10n.searchPlaceholder
        if field.placeholderString != placeholder {
            field.placeholderString = placeholder
            field.placeholderAttributedString = NSAttributedString(
                string: placeholder,
                attributes: [
                    .foregroundColor: NSColor.white.withAlphaComponent(0.5),
                    .font: NSFont.monospacedSystemFont(ofSize: 15, weight: .regular)
                ]
            )
        }
        if field.stringValue != text {
            field.stringValue = text
            // Intentionally do NOT auto-select the last segment on every text change —
            // Tab completion and arrow nav update text programmatically and the user has
            // explicitly asked for no surprise selections. Initial selection is handled in
            // makeNSView; other explicit selection requests go through selectAllTrigger.
        }
        if context.coordinator.lastCaretToEndTrigger != caretToEndTrigger {
            context.coordinator.lastCaretToEndTrigger = caretToEndTrigger
            DispatchQueue.main.async {
                if let editor = field.currentEditor() as? NSTextView {
                    let len = (field.stringValue as NSString).length
                    editor.setSelectedRange(NSRange(location: len, length: 0))
                }
            }
        }
        if context.coordinator.lastSelectAllTrigger != selectAllTrigger {
            context.coordinator.lastSelectAllTrigger = selectAllTrigger
            DispatchQueue.main.async {
                field.window?.makeFirstResponder(field)
                if let editor = field.currentEditor() as? NSTextView {
                    editor.selectAll(nil)
                }
            }
        }
        // Sync caret visibility
        if let editor = field.currentEditor() as? NSTextView {
            editor.insertionPointColor = caretVisible ? .white : .clear
        } else {
            // Editor not yet attached — apply on next runloop
            DispatchQueue.main.async {
                if let editor = field.currentEditor() as? NSTextView {
                    editor.insertionPointColor = caretVisible ? .white : .clear
                }
            }
        }
    }

    /// Selects the last path segment and scrolls to show it.
    /// For "Impots/2021/" → selects "2021/", for "Impots/2021/Cry" → selects "Cry"
    static func selectLastSegment(in field: NSTextField) {
        guard let editor = field.currentEditor() as? NSTextView else { return }
        let str = field.stringValue
        if str.hasSuffix("/") {
            let withoutTrailing = str.dropLast()
            let lastSlash = withoutTrailing.lastIndex(of: "/")
            let segmentStart = lastSlash.map { withoutTrailing.index(after: $0) } ?? withoutTrailing.startIndex
            let nsRange = NSRange(segmentStart..., in: str)
            editor.setSelectedRange(nsRange)
            editor.scrollRangeToVisible(nsRange)
        } else if !str.isEmpty, let lastSlash = str.lastIndex(of: "/") {
            let segmentStart = str.index(after: lastSlash)
            let nsRange = NSRange(segmentStart..., in: str)
            editor.setSelectedRange(nsRange)
            editor.scrollRangeToVisible(nsRange)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, NSTextFieldDelegate {
        let parent: PathTextField
        /// Last observed value of `selectAllTrigger` — when the binding bumps, we select-all.
        var lastSelectAllTrigger: Int = 0
        /// Last observed value of `caretToEndTrigger`.
        var lastCaretToEndTrigger: Int = 0
        var keyMonitor: Any?

        // MARK: - Backspace preview cycle state
        /// After a default deleteBackward, what should we do next.
        enum PendingDeleteAction { case none, initialPreview, rePreview }
        var pendingAfterDelete: PendingDeleteAction = .none
        /// Whether a preview text selection is currently active (the user's last action
        /// left the field with a segment highlighted as a "pre-delete" hint).
        var previewSelectionActive = false
        /// Caret position to restore if the preview times out with no action.
        var previewRestoreLocation: Int = 0
        /// 3s auto-restore timer.
        var previewTimer: Timer?
        /// Weak reference to the field for timer callbacks.
        weak var previewField: NSTextField?

        init(_ parent: PathTextField) {
            self.parent = parent
        }

        deinit {
            if let monitor = keyMonitor {
                NSEvent.removeMonitor(monitor)
            }
            previewTimer?.invalidate()
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue

            switch pendingAfterDelete {
            case .initialPreview, .rePreview:
                pendingAfterDelete = .none
                DispatchQueue.main.async {
                    self.applyPreviewSelection(in: field)
                }
            case .none:
                // Any non-delete text change cancels an active preview (e.g. user typed a char
                // while the preview selection was shown and it got replaced).
                if previewSelectionActive {
                    cancelPreview()
                }
            }
        }

        // MARK: - Preview helpers

        /// Selects the last segment of the field's current text as a "delete preview".
        /// Starts a 3s timer that restores the caret if no further action is taken.
        private func applyPreviewSelection(in field: NSTextField) {
            guard let editor = field.currentEditor() as? NSTextView else {
                cancelPreview()
                return
            }
            let text = field.stringValue
            // Only in path mode (must start with `/`) with a non-empty segment after the last `/`.
            guard text.hasPrefix("/"), let lastSlashIdx = text.lastIndex(of: "/") else {
                cancelPreview()
                return
            }
            let segmentStart = text.index(after: lastSlashIdx)
            guard segmentStart < text.endIndex else {
                cancelPreview()
                return
            }
            let nsStart = text.distance(from: text.startIndex, to: segmentStart)
            let nsLength = text.distance(from: segmentStart, to: text.endIndex)

            previewRestoreLocation = text.count
            editor.setSelectedRange(NSRange(location: nsStart, length: nsLength))
            previewSelectionActive = true
            previewField = field

            // Restart 3s auto-restore timer
            previewTimer?.invalidate()
            previewTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
                self?.restorePreviewCaret()
            }
        }

        private func restorePreviewCaret() {
            guard previewSelectionActive, let field = previewField,
                  let editor = field.currentEditor() as? NSTextView else {
                cancelPreview()
                return
            }
            let loc = min(previewRestoreLocation, field.stringValue.count)
            editor.setSelectedRange(NSRange(location: loc, length: 0))
            cancelPreview()
        }

        private func cancelPreview() {
            previewSelectionActive = false
            previewTimer?.invalidate()
            previewTimer = nil
            previewField = nil
        }

        /// Handles deleteBackward with the 2-stage preview cycle.
        /// Returns true to consume the event, false to let NSTextField perform the default action.
        private func handleDeleteBackward(_ field: NSTextField) -> Bool {
            guard let editor = field.currentEditor() as? NSTextView else { return false }
            let text = field.stringValue
            let selectedRange = editor.selectedRange

            // Non-path mode → default delete, no preview
            if !text.hasPrefix("/") {
                cancelPreview()
                return false
            }

            // Caret must be at the end of the field (no mid-text edits trigger the cycle)
            let caretAtEnd = selectedRange.location + selectedRange.length == (text as NSString).length
            if !caretAtEnd {
                cancelPreview()
                return false
            }

            // Preview currently shown → delete the selection and re-preview the new last segment
            if previewSelectionActive && selectedRange.length > 0 {
                previewSelectionActive = false
                previewTimer?.invalidate()
                previewTimer = nil
                pendingAfterDelete = .rePreview
                return false // NSTextField deletes the selection
            }

            // No active preview → default char delete, then preview what remains of the last segment
            pendingAfterDelete = .initialPreview
            return false
        }

        func control(
            _ control: NSControl,
            textView: NSTextView,
            doCommandBy commandSelector: Selector
        ) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.insertTab(_:)):
                // If a preview selection is showing, collapse the caret to the end so that
                // Tab completion doesn't leave stale highlight covering the new text.
                if previewSelectionActive {
                    let len = (textView.string as NSString).length
                    textView.setSelectedRange(NSRange(location: len, length: 0))
                }
                cancelPreview()
                parent.onTab()
                return true

            case #selector(NSResponder.cancelOperation(_:)):
                cancelPreview()
                parent.onEscape()
                return true

            case #selector(NSResponder.insertNewline(_:)):
                cancelPreview()
                parent.onReturn()
                return true

            case #selector(NSResponder.moveUp(_:)):
                cancelPreview()
                return parent.onArrowUp()

            case #selector(NSResponder.moveDown(_:)):
                cancelPreview()
                return parent.onArrowDown()

            case #selector(NSResponder.moveLeft(_:)):
                cancelPreview()
                return parent.onArrowLeft()

            case #selector(NSResponder.moveRight(_:)):
                cancelPreview()
                return parent.onArrowRight()

            case #selector(NSResponder.deleteBackward(_:)):
                guard let field = control as? NSTextField else { return false }
                return handleDeleteBackward(field)

            case #selector(NSResponder.selectAll(_:)):
                // Let NSTextField handle Cmd+A natively
                return false

            default:
                return false
            }
        }
    }
}
