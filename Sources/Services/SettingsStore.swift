import Foundation
import ServiceManagement
import SwiftUI

class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    @Published var folders: [DestinationFolder] = [] {
        didSet { saveFolders() }
    }

    static let defaultExcludedFolders = [
        "node_modules", ".git", ".build", ".svn", ".hg",
        "__pycache__", ".venv", "venv", ".env",
        "Pods", "DerivedData", ".gradle", "build",
        ".cache", ".npm", ".yarn", "dist",
        ".Trash", ".Spotlight-V100", ".fseventsd"
    ]

    @Published var excludedFolders: [String] = defaultExcludedFolders {
        didSet { UserDefaults.standard.set(excludedFolders, forKey: "excludedFolders") }
    }

    @Published var ollamaModel: String = "gemma2:9b" {
        didSet { UserDefaults.standard.set(ollamaModel, forKey: "ollamaModel") }
    }

    @Published var launchAtLogin: Bool = false

    @Published var language: AppLanguage = .en {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "appLanguage") }
    }

    private let foldersKey = "destinationFolders"

    private init() {
        load()
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = enabled
        } catch {
            // Registration failed, keep current state
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: foldersKey),
           let decoded = try? JSONDecoder().decode([DestinationFolder].self, from: data) {
            folders = decoded
        } else {
            // Default: user's home folder so the app works out of the box
            let homeURL = FileManager.default.homeDirectoryForCurrentUser
            folders = [DestinationFolder(name: homeURL.lastPathComponent, path: homeURL.path)]
        }
        if let excluded = UserDefaults.standard.stringArray(forKey: "excludedFolders") {
            excludedFolders = excluded
        }
        if let model = UserDefaults.standard.string(forKey: "ollamaModel") {
            ollamaModel = model
        }
        if let raw = UserDefaults.standard.string(forKey: "appLanguage"),
           let lang = AppLanguage(rawValue: raw) {
            language = lang
        }
    }

    private func saveFolders() {
        guard let data = try? JSONEncoder().encode(folders) else { return }
        UserDefaults.standard.set(data, forKey: foldersKey)
    }

    func addFolder(url: URL) {
        let folder = DestinationFolder(
            name: url.lastPathComponent,
            path: url.path
        )
        folders.append(folder)
    }

    func removeFolder(at offsets: IndexSet) {
        folders.remove(atOffsets: offsets)
    }

    func removeFolder(id: UUID) {
        folders.removeAll { $0.id == id }
    }
}
