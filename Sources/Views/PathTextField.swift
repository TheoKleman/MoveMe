import AppKit
import SwiftUI

/// NSViewRepresentable wrapping NSTextField for terminal-like key interception.
/// Intercepts Tab, Escape, Enter, arrows, and segment-delete that SwiftUI TextField cannot handle.
struct PathTextField: NSViewRepresentable {
    @Binding var text: String
    var onTab: () -> Void
    var onEscape: () -> Void
    var onArrowUp: () -> Void
    var onArrowDown: () -> Void
    var onArrowLeft: () -> Bool   // returns true if consumed (folder nav), false for cursor move
    var onArrowRight: () -> Bool  // returns true if consumed (folder nav), false for cursor move
    var onDeleteSegment: () -> Bool // returns true if a segment was deleted (consume event)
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
        field.placeholderString = "Rechercher ou appuyez sur /"
        field.placeholderAttributedString = NSAttributedString(
            string: "Rechercher ou appuyez sur /",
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
        if field.stringValue != text {
            field.stringValue = text
            DispatchQueue.main.async {
                Self.selectLastSegment(in: field)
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
        /// Track whether a deleteBackward just happened so we can re-select after
        var pendingDeleteReselect = false
        var keyMonitor: Any?

        init(_ parent: PathTextField) {
            self.parent = parent
        }

        deinit {
            if let monitor = keyMonitor {
                NSEvent.removeMonitor(monitor)
            }
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue

            // After a default deletion (not handled by onDeleteSegment),
            // re-select the last segment
            if pendingDeleteReselect {
                pendingDeleteReselect = false
                DispatchQueue.main.async {
                    PathTextField.selectLastSegment(in: field)
                }
            }
        }

        func control(
            _ control: NSControl,
            textView: NSTextView,
            doCommandBy commandSelector: Selector
        ) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.insertTab(_:)):
                parent.onTab()
                return true

            case #selector(NSResponder.cancelOperation(_:)):
                parent.onEscape()
                return true

            case #selector(NSResponder.insertNewline(_:)):
                parent.onReturn()
                return true

            case #selector(NSResponder.moveUp(_:)):
                parent.onArrowUp()
                return true

            case #selector(NSResponder.moveDown(_:)):
                parent.onArrowDown()
                return true

            case #selector(NSResponder.moveLeft(_:)):
                return parent.onArrowLeft()

            case #selector(NSResponder.moveRight(_:)):
                return parent.onArrowRight()

            case #selector(NSResponder.deleteBackward(_:)):
                let handled = parent.onDeleteSegment()
                if !handled {
                    // Let NSTextField do the default delete, then re-select
                    pendingDeleteReselect = true
                }
                return handled

            case #selector(NSResponder.selectAll(_:)):
                // Let NSTextField handle Cmd+A natively
                return false

            default:
                return false
            }
        }
    }
}
