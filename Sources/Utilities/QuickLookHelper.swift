import AppKit
import Quartz

/// NSObject bridge for QLPreviewPanel data source and delegate
class QuickLookHelper: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookHelper()

    var fileURLs: [URL] = []

    func show(for urls: [URL]) {
        fileURLs = urls

        guard let panel = QLPreviewPanel.shared() else { return }

        panel.dataSource = self
        panel.delegate = self

        if panel.isVisible {
            panel.reloadData()
        } else {
            panel.makeKeyAndOrderFront(nil)
        }

        // Keep Quick Look above our statusBar-level panel
        panel.level = .init(NSWindow.Level.statusBar.rawValue + 1)
    }

    func toggle(for urls: [URL]) {
        guard let panel = QLPreviewPanel.shared() else { return }

        if panel.isVisible {
            panel.close()
        } else {
            show(for: urls)
        }
    }

    func dismiss() {
        guard let panel = QLPreviewPanel.shared(), panel.isVisible else { return }
        panel.close()
    }

    // MARK: - QLPreviewPanelDataSource

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        fileURLs.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        fileURLs[index] as NSURL
    }
}
