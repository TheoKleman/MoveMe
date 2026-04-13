import AppKit
import Combine
import HotKey
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {

    private var hotKey: HotKey?
    private var statusItem: NSStatusItem!
    private var accessibilityTimer: Timer?
    private var settingsCloseObserver: Any?
    private var folderCountBeforeSettings: Int = 0

    private var resignObserver: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        setupStatusItem()
        registerHotKey()

        // Close panel when app loses focus (user clicked another app)
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                PanelController.shared.dismiss()
            }
        }

        // Request accessibility, then warm up file permissions once granted
        let trusted = AXIsProcessTrustedWithOptions(
            [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        )
        if trusted {
            warmUpPermissions()
        } else {
            // Poll until accessibility is granted, then warm up
            accessibilityTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
                if AXIsProcessTrusted() {
                    timer.invalidate()
                    self?.accessibilityTimer = nil
                    self?.warmUpPermissions()
                }
            }
        }
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }

    // MARK: - Menu Bar Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "arrow.right.doc.on.clipboard", accessibilityDescription: "MoveMe")
        }

        rebuildStatusMenu()

        // Rebuild menu when language changes
        languageObserver = SettingsStore.shared.$language
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.rebuildStatusMenu() }
            }
    }

    private var languageObserver: AnyCancellable?

    private func rebuildStatusMenu() {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: L10n.menuPreferences, action: #selector(openSettingsAction), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: L10n.menuQuit, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    @objc private func openSettingsAction() {
        openSettingsFromMenu()
    }

    // MARK: - Permissions

    /// Pre-trigger permissions (Finder AppleScript + file system access) at launch
    private func warmUpPermissions() {
        DispatchQueue.global(qos: .utility).async {
            _ = FinderBridge.selectedFiles()
            let fm = FileManager.default
            for folder in SettingsStore.shared.folders {
                _ = try? fm.contentsOfDirectory(at: folder.url, includingPropertiesForKeys: nil)
            }
        }
    }

    /// Pre-trigger file access for new folders added in settings
    private func warmUpNewFolders() {
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            for folder in SettingsStore.shared.folders {
                _ = try? fm.contentsOfDirectory(at: folder.url, includingPropertiesForKeys: nil)
            }
        }
    }

    // MARK: - Global Keyboard Shortcut

    func registerHotKey() {
        hotKey = HotKey(key: .s, modifiers: [.control, .shift])
        hotKey?.keyDownHandler = { [weak self] in
            self?.handleHotKeyPressed()
        }
    }

    private func handleHotKeyPressed() {
        let urls = FinderBridge.selectedFiles()

        guard !urls.isEmpty else {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "MoveMe"
            alert.informativeText = L10n.alertNoFilesSelected
            alert.alertStyle = .informational
            alert.addButton(withTitle: L10n.ok)
            alert.runModal()
            return
        }

        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            PanelController.shared.showMovePanel(for: urls)
        }
    }

    // MARK: - Finder Services

    @objc func handleServices(
        _ pboard: NSPasteboard,
        userData: String,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        guard let urls = pboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL] else { return }

        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            PanelController.shared.showMovePanel(for: urls)
        }
    }

    // MARK: - Settings

    private var settingsWindow: NSWindow?

    func openSettingsFromMenu() {
        if let window = settingsWindow, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        // Remember folder count to detect additions
        folderCountBeforeSettings = SettingsStore.shared.folders.count

        let settingsView = SettingsWindow()
            .environmentObject(SettingsStore.shared)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 500),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.settingsWindowTitle
        window.contentView = NSHostingView(rootView: settingsView)
        window.center()
        window.isReleasedWhenClosed = false
        self.settingsWindow = window

        // Watch for settings window close — warm up new folders
        settingsCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            if SettingsStore.shared.folders.count > self.folderCountBeforeSettings {
                self.warmUpNewFolders()
            }
            if let observer = self.settingsCloseObserver {
                NotificationCenter.default.removeObserver(observer)
                self.settingsCloseObserver = nil
            }
        }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
