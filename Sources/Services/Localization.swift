import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case en
    case fr

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .en: return "English"
        case .fr: return "Français"
        }
    }
}

/// Runtime-switchable translations. Each property reads `SettingsStore.shared.language`
/// so SwiftUI views observing the store re-render when the user changes language.
enum L10n {
    private static var lang: AppLanguage { SettingsStore.shared.language }

    private static func t(_ en: String, _ fr: String) -> String {
        lang == .fr ? fr : en
    }

    // MARK: - App / menus / alerts

    static var menuPreferences: String  { t("Preferences…", "Préférences…") }
    static var menuQuit: String         { t("Quit MoveMe", "Quitter MoveMe") }
    static var ok: String               { t("OK", "OK") }
    static var alertNoFilesSelected: String {
        t("No files selected in Finder.", "Aucun fichier sélectionné dans le Finder.")
    }
    static var alertNoFoldersConfigured: String {
        t("No destination folder configured. Open Preferences to add one.",
          "Aucun dossier de destination configuré. Ouvrez les Préférences pour en ajouter.")
    }
    static var moveErrorTitle: String   { t("Move error", "Erreur de déplacement") }
    static var settingsWindowTitle: String { t("MoveMe — Preferences", "MoveMe — Préférences") }

    // MARK: - Settings window

    static var tabGeneral: String  { t("General", "Général") }
    static var tabFolders: String  { t("Folders", "Dossiers") }
    static var tabAI: String       { t("AI", "IA") }

    static var howItWorks: String  { t("How it works", "Comment ça marche") }
    static var step1: String { t("Select files in Finder", "Sélectionnez des fichiers dans le Finder") }
    static var step2: String { t("Press Ctrl+Shift+S (or right-click → Services)",
                                 "Appuyez sur Ctrl+Shift+S (ou clic droit → Services)") }
    static var step3: String { t("Pick the destination via the browser",
                                 "Choisissez la destination via le navigateur") }
    static var step4: String { t("Confirm to move, or undo with ⌘Z",
                                 "Validez pour déplacer, ou annulez avec ⌘Z") }

    static var shortcutTitle: String { t("Keyboard shortcut", "Raccourci clavier") }
    static var shortcutDescription: String {
        t("Select files in Finder, then use this shortcut to quickly pick where to move them.",
          "Sélectionnez des fichiers dans le Finder, puis utilisez ce raccourci pour choisir rapidement où les déplacer.")
    }

    static var startupTitle: String { t("Startup", "Démarrage") }
    static var startupDescription: String {
        t("Launch MoveMe automatically when you log in so it's always ready.",
          "Lancez MoveMe automatiquement à l'ouverture de votre session pour qu'il soit toujours prêt.")
    }
    static var launchAtLogin: String { t("Launch at login", "Lancer au démarrage") }

    static var languageTitle: String { t("Language", "Langue") }
    static var languageDescription: String {
        t("Choose the language used throughout the app.",
          "Choisissez la langue utilisée dans toute l'application.")
    }

    static var foldersHeader: String {
        t("These folders are the possible destinations. They will appear in the picker when you move files.",
          "Ces dossiers sont les destinations possibles. Ils apparaîtront dans le navigateur lorsque vous déplacerez des fichiers.")
    }
    static var addFolder: String { t("Add folder", "Ajouter un dossier") }
    static func folderCount(_ n: Int) -> String {
        lang == .fr
            ? "\(n) dossier\(n != 1 ? "s" : "")"
            : "\(n) folder\(n != 1 ? "s" : "")"
    }
    static var removeFolderTooltip: String { t("Remove this folder", "Supprimer ce dossier") }
    static var openPanelMessage: String {
        t("Choose a destination folder", "Choisissez un dossier de destination")
    }
    static var openPanelPrompt: String { t("Add", "Ajouter") }

    static var aiTitle: String { t("Smart rename", "Renommage intelligent") }
    static var aiDescription: String {
        t("After a move, MoveMe can suggest renaming the file to match the destination folder's naming convention. Analysis is done locally via Ollama — no data leaves your Mac.",
          "Après un déplacement, MoveMe peut proposer de renommer le fichier pour suivre la convention de nommage du dossier de destination. L'analyse est faite localement via Ollama — aucune donnée ne quitte votre Mac.")
    }
    static var save: String { t("Save", "Enregistrer") }
    static var installOllama: String { t("Install Ollama", "Installer Ollama") }
    static var browseModels: String { t("Browse models", "Parcourir les modèles") }
    static var enterModelName: String { t("Enter a model name.", "Entrez un nom de modèle.") }
    static var ollamaNotRunning: String {
        t("Ollama is not running. Start it with 'ollama serve'.",
          "Ollama n'est pas lancé. Démarrez-le avec 'ollama serve'.")
    }
    static func errorMessage(_ detail: String) -> String {
        t("Error: \(detail)", "Erreur : \(detail)")
    }

    static var aiHowTitle: String { t("How it works", "Comment ça marche") }
    static var aiStep1: String { t("Install Ollama and download a model",
                                   "Installez Ollama et téléchargez un modèle") }
    static var aiStep2: String { t("Move a file into a folder with a naming convention",
                                   "Déplacez un fichier dans un dossier avec une convention") }
    static var aiStep3: String { t("MoveMe suggests a name that follows the convention",
                                   "MoveMe propose un nom qui suit la convention") }
    static var aiStep4: String { t("Edit or accept the suggestion with Enter",
                                   "Modifiez ou validez la suggestion avec Entrée") }

    // MARK: - Move panel

    static func moveHeaderFile(_ n: Int) -> String {
        lang == .fr
            ? (n == 1 ? "Déplacer le fichier" : "Déplacer \(n) fichiers")
            : (n == 1 ? "Move file" : "Move \(n) files")
    }
    static func moveHeaderFolder(_ n: Int) -> String {
        lang == .fr
            ? (n == 1 ? "Déplacer le dossier" : "Déplacer \(n) dossiers")
            : (n == 1 ? "Move folder" : "Move \(n) folders")
    }
    static func moveHeaderMixed(_ n: Int) -> String {
        lang == .fr ? "Déplacer \(n) éléments" : "Move \(n) items"
    }
    static func moreItems(_ first3: String, count: Int) -> String {
        let remaining = count - 3
        return lang == .fr
            ? "\(first3) et \(remaining) autre\(remaining > 1 ? "s" : "")"
            : "\(first3) and \(remaining) other\(remaining > 1 ? "s" : "")"
    }
    static var examine: String          { t("Preview", "Examiner") }
    static var destinationFolder: String { t("Destination folder", "Dossier cible") }
    static var cancel: String           { t("Cancel", "Annuler") }
    static var move: String             { t("Move", "Déplacer") }

    // MARK: - Rename view

    static func renameHeaderFile(_ n: Int) -> String {
        lang == .fr
            ? (n == 1 ? "Renommer le fichier" : "Renommer les \(n) fichiers")
            : (n == 1 ? "Rename file" : "Rename \(n) files")
    }
    static func renameHeaderFolder(_ n: Int) -> String {
        lang == .fr
            ? (n == 1 ? "Renommer le dossier" : "Renommer les \(n) dossiers")
            : (n == 1 ? "Rename folder" : "Rename \(n) folders")
    }
    static func renameHeaderMixed(_ n: Int) -> String {
        lang == .fr ? "Renommer les \(n) éléments" : "Rename \(n) items"
    }
    static func filesCountShort(_ n: Int) -> String {
        lang == .fr ? "\(n) fichiers" : "\(n) files"
    }
    static func modelSuggestingName(_ model: String) -> String {
        lang == .fr ? "\(model) suggère un nom" : "\(model) is suggesting a name"
    }
    static var renameAndMove: String    { t("Rename and move", "Renommer et déplacer") }
    static var moveWithoutRename: String { t("Move without renaming", "Déplacer sans renommer") }

    // MARK: - Path picker

    static var searchPlaceholder: String {
        t("Search or press /", "Rechercher ou appuyer sur /")
    }

    static var hintNavigate: String { t("navigate", "naviguer") }
    static var hintComplete: String { t("complete", "compléter") }
    static var hintConfirm: String  { t("confirm", "confirmer") }
    static var hintCancel: String   { t("cancel", "annuler") }

    static var createFolder: String  { t("Create folder", "Créer le dossier") }
    static var createFolders: String { t("Create folders", "Créer les dossiers") }
    static func createQuoted(_ path: String) -> String {
        lang == .fr ? "Créer « \(path) »" : "Create \u{201C}\(path)\u{201D}"
    }
    static func moreUp(_ n: Int) -> String {
        lang == .fr ? "↑ \(n) de plus" : "↑ \(n) more"
    }
    static func moreDown(_ n: Int) -> String {
        lang == .fr ? "↓ \(n) de plus" : "↓ \(n) more"
    }
    static var invalidFolderName: String { t("Invalid folder name", "Nom de dossier invalide") }
    static func createHere(multiple: Bool) -> String {
        if lang == .fr {
            return multiple ? "Créer les dossiers ici ?" : "Créer le dossier ici ?"
        } else {
            return multiple ? "Create folders here?" : "Create folder here?"
        }
    }
    static var confirmAction: String { t("Confirm", "Confirmer") }
    static func createIn(_ path: String) -> String {
        lang == .fr ? "Créer « \(path) » dans…" : "Create \u{201C}\(path)\u{201D} in…"
    }
    static var escCancel: String { t("Esc cancel", "Esc annuler") }

    // MARK: - Undo toast

    static var undo: String { t("Undo", "Annuler") }
    static func undoWithCount(_ n: Int) -> String {
        lang == .fr ? "Annuler (\(n) fichiers)" : "Undo (\(n) files)"
    }
    static var undoFailedTitle: String { t("Cannot undo", "Impossible d'annuler") }

    // MARK: - Service errors (surfaced via LocalizedError.errorDescription)

    static func destinationNotFound(_ path: String) -> String {
        t("Destination folder no longer exists: \(path)",
          "Le dossier de destination n'existe plus : \(path)")
    }
    static func ollamaModelNotFound(_ model: String) -> String {
        t("Model '\(model)' not found. Run: ollama pull \(model)",
          "Modèle « \(model) » introuvable. Lancez : ollama pull \(model)")
    }
    static func ollamaServerError(_ detail: String) -> String {
        t("Ollama error: \(detail)", "Erreur Ollama : \(detail)")
    }
}
