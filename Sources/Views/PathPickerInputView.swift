import SwiftUI

/// Terminal-like path input with two modes:
/// - **Navigation** (starts with `/`): browse folders hierarchically `/root/sub/...`
/// - **Search** (no leading `/`): search across all roots and subfolders
struct PathPickerInputView: View {
    @Binding var selectedRootID: UUID
    @Binding var selectedSubfolder: String
    let folders: [DestinationFolder]
    var startInSearchMode: Bool = false
    let onExit: () -> Void
    var onCancel: (() -> Void)? = nil

    @State private var inputText: String = ""
    @State private var highlightedIndex: Int = -1
    /// Subfolders of the currently navigated root (nav mode)
    @State private var availableSubfolders: [String] = []
    /// All paths across all roots for search mode: "rootName/sub/path"
    @State private var allSearchPaths: [String] = []
    @State private var currentRootID: UUID? = nil
    private let maxSuggestions = 20
    private let visibleRows = 10

    @State private var originalRootID: UUID = UUID()
    @State private var originalSubfolder: String = ""
    @State private var createError: String? = nil

    /// Multi-step creation flow state
    @State private var creationStage: CreationStage = .idle

    /// Set by programmatic text mutations (arrow nav, tab, etc.) to prevent the
    /// "user-typed-so-return-to-field" heuristic in `.onChange(of: inputText)`.
    @State private var suppressHighlightReset: Bool = false

    /// Snapshot of `inputText` taken when entering `.pickingParent`, restored on Esc.
    @State private var preParentPickerInput: String = ""

    /// Counter bumped to trigger a select-all in the NSTextField (e.g. on Esc-restore).
    @State private var selectAllTrigger: Int = 0

    /// Counter bumped to collapse the caret at the end of the field on dropdown→field transitions.
    @State private var caretToEndTrigger: Int = 0

    // MARK: - Creation Types

    /// What kind of new-folder intent is currently detected from the input
    private enum PendingCreation: Equatable {
        /// Nav mode: user typed `/Root/new/sub` — root is resolved, only subPath is new
        case nav(rootID: UUID, subPath: String)
        /// Search mode: user typed `foo` (or `foo/bar`) with no matching results intent
        case search(path: String)
        /// Nav mode at root level: user typed `/foo` but `foo` is not a known root
        case rootless(path: String)

        var newFolderPath: String {
            switch self {
            case .nav(_, let p), .search(let p), .rootless(let p): return p
            }
        }
    }

    /// Multi-step flow for creations that need a parent picker
    private enum CreationStage: Equatable {
        case idle
        /// User confirmed "Créer X" in search/rootless; now navigating to pick a parent
        case pickingParent(newFolderPath: String)
        /// Parent picked — showing inline confirmation
        case confirming(newFolderPath: String, parentRootID: UUID, parentSub: String)
    }

    // MARK: - Mode

    private var isSearchMode: Bool { !inputText.hasPrefix("/") }

    /// Validate a folder path (may contain `/` for nested creation). Each segment must be non-empty,
    /// not start with `.`, and contain no forbidden characters.
    private func isValidFolderPath(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        let segments = trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !segments.isEmpty else { return false }
        let forbidden: Set<Character> = [":", "\0"]
        for seg in segments {
            let s = seg.trimmingCharacters(in: .whitespaces)
            if s.isEmpty { return false }
            if s.hasPrefix(".") { return false }
            if s.contains(where: { forbidden.contains($0) }) { return false }
        }
        return true
    }

    // MARK: - Navigation Parsing

    /// The "directory" part up to and including the last `/`
    private var navDir: String {
        guard let lastSlash = inputText.lastIndex(of: "/") else { return "/" }
        return String(inputText[inputText.startIndex...lastSlash])
    }

    /// The query typed after the last `/`
    private var navQuery: String {
        guard let lastSlash = inputText.lastIndex(of: "/") else { return "" }
        let after = inputText.index(after: lastSlash)
        return after < inputText.endIndex ? String(inputText[after...]) : ""
    }

    /// Root folder matching the first path component, if any
    private var navRoot: DestinationFolder? {
        let stripped = String(navDir.dropFirst()) // remove leading "/"
        let trimmed = stripped.hasSuffix("/") ? String(stripped.dropLast()) : stripped
        guard !trimmed.isEmpty else { return nil }
        let rootName = String(trimmed.split(separator: "/", maxSplits: 1).first ?? "")
        return folders.first(where: { $0.name.lowercased() == rootName.lowercased() })
    }

    /// Subfolder prefix within the root (everything between root name and the trailing query)
    private var navSubPrefix: String {
        let stripped = String(navDir.dropFirst())
        let trimmed = stripped.hasSuffix("/") ? String(stripped.dropLast()) : stripped
        guard !trimmed.isEmpty else { return "" }
        let parts = trimmed.split(separator: "/", maxSplits: 1)
        return parts.count > 1 ? String(parts[1]) : ""
    }

    // MARK: - Pending Creation Detection

    /// Returns a pending creation intent when the current input describes a new folder.
    /// Only active in `.idle` stage — suppressed during parent picker / confirming.
    private var pendingCreation: PendingCreation? {
        guard case .idle = creationStage else { return nil }

        // Search mode: any non-empty valid folder-ish query suggests creation
        if isSearchMode {
            let query = inputText.trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty, isValidFolderPath(query) else { return nil }
            return .search(path: query)
        }

        // Nav mode inside a known root — existing behavior
        if let root = navRoot {
            let sub = navSubPrefix
            let query = navQuery

            let fullPath: String
            if query.isEmpty {
                guard !sub.isEmpty else { return nil } // "/Root/" is valid
                fullPath = sub
            } else {
                guard filteredSuggestions.isEmpty else { return nil }
                fullPath = sub.isEmpty ? query : "\(sub)/\(query)"
            }
            let dirURL = root.url.appendingPathComponent(fullPath)
            if FileManager.default.fileExists(atPath: dirURL.path) { return nil }
            guard isValidFolderPath(fullPath) else { return nil }
            return .nav(rootID: root.id, subPath: fullPath)
        }

        // Nav mode at root level without matching root: `/foo` where `foo` is not a known root
        let stripped = String(inputText.dropFirst())
        let trimmed = stripped.hasSuffix("/") ? String(stripped.dropLast()) : stripped
        guard !trimmed.isEmpty else { return nil }
        let firstSegment = String(trimmed.split(separator: "/").first ?? "")
        let rootMatches = folders.contains { $0.name.lowercased() == firstSegment.lowercased() }
        if rootMatches { return nil }
        // Only propose when nothing in the suggestions list matches either
        guard filteredSuggestions.isEmpty else { return nil }
        guard isValidFolderPath(trimmed) else { return nil }
        return .rootless(path: trimmed)
    }

    /// Number of folder levels that need to be created under a given root (for label pluralization)
    private func foldersToCreateCount(path: String, root: DestinationFolder) -> Int {
        let components = path.split(separator: "/")
        var existing = root.url
        var toCreate = 0
        for component in components {
            existing = existing.appendingPathComponent(String(component))
            if !FileManager.default.fileExists(atPath: existing.path) {
                toCreate += 1
            }
        }
        return max(toCreate, 1)
    }

    // MARK: - URL Helpers

    /// Build the filesystem URL for a suggestion path
    private func suggestionURL(_ path: String) -> URL? {
        if isSearchMode {
            return urlForFullPath(path)
        } else if let root = navRoot {
            let sub = navSubPrefix
            let full = sub.isEmpty ? path : "\(sub)/\(path)"
            return root.url.appendingPathComponent(full)
        } else {
            return folders.first(where: { $0.name == path })?.url
        }
    }

    /// Parse "rootName/sub/path" into a URL
    private func urlForFullPath(_ fullPath: String) -> URL? {
        let parts = fullPath.split(separator: "/", maxSplits: 1)
        guard let rootName = parts.first,
              let root = folders.first(where: { $0.name.lowercased() == String(rootName).lowercased() })
        else { return nil }
        return parts.count > 1
            ? root.url.appendingPathComponent(String(parts[1]))
            : root.url
    }

    /// Finder tag color for a suggestion path
    private func folderTagColor(for path: String) -> Color? {
        guard let url = suggestionURL(path) else { return nil }
        guard let values = try? url.resourceValues(forKeys: [.tagNamesKey]),
              let tags = values.tagNames, let firstTag = tags.first else { return nil }
        switch firstTag {
        case "Red", "Rouge":     return .red
        case "Orange":           return .orange
        case "Yellow", "Jaune":  return .yellow
        case "Green", "Vert":    return .green
        case "Blue", "Bleu":     return .blue
        case "Purple", "Violet": return .purple
        case "Gray", "Gris":     return .gray
        default:                 return nil
        }
    }

    // MARK: - Suggestions

    private var filteredSuggestions: [String] {
        isSearchMode ? searchSuggestions : navSuggestions
    }

    private var navSuggestions: [String] {
        let q = navQuery.lowercased()

        guard let root = navRoot else {
            // At "/" — show root folder names
            let names = folders.map { $0.name }
            if q.isEmpty { return Array(names.prefix(maxSuggestions)) }
            return filterAndRank(names, query: q)
        }

        // Inside a root: show direct children at current level
        let sub = navSubPrefix
        var directChildren: [String] = availableSubfolders.compactMap { path in
            if sub.isEmpty {
                return path.contains("/") ? nil : path
            } else {
                let prefix = sub + "/"
                guard path.hasPrefix(prefix) else { return nil }
                let remainder = String(path.dropFirst(prefix.count))
                return remainder.contains("/") ? nil : remainder
            }
        }
        // Fallback: live scan when pre-scanned data doesn't cover this depth
        if directChildren.isEmpty, !sub.isEmpty {
            let dirURL = root.url.appendingPathComponent(sub)
            if let contents = try? FileManager.default.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) {
                directChildren = contents
                    .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
                    .map { $0.lastPathComponent }
                    .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            }
        }

        if q.isEmpty { return Array(directChildren.prefix(maxSuggestions)) }
        return filterAndRank(directChildren, query: q)
    }

    private var searchSuggestions: [String] {
        let query = inputText.lowercased().trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        let words = query.split(separator: " ").map { String($0) }

        let matches = allSearchPaths.filter { path in
            let segments = path.lowercased().split(separator: "/").map { String($0) }
            guard let last = segments.last else { return false }
            // Last segment must match at least one word (don't show children of matching folders)
            guard words.contains(where: { last.contains($0) }) else { return false }
            // All words must appear somewhere in the path
            return words.allSatisfy { word in
                segments.contains { $0.contains(word) }
            }
        }

        // Rank: last segment starts with a word > last segment contains a word
        let lastComponent = { (p: String) in p.split(separator: "/").last.map(String.init) ?? p }
        let prefixMatches = matches.filter { p in
            let l = lastComponent(p).lowercased()
            return words.contains { l.hasPrefix($0) }
        }
        let rest = matches.filter { p in
            let l = lastComponent(p).lowercased()
            return !words.contains { l.hasPrefix($0) }
        }
        return Array((prefixMatches + rest).prefix(maxSuggestions))
    }

    private func filterAndRank(_ items: [String], query: String) -> [String] {
        let p = items.filter { $0.lowercased().hasPrefix(query) }
        let c = items.filter { !$0.lowercased().hasPrefix(query) && $0.lowercased().contains(query) }
        return Array((p + c).prefix(maxSuggestions))
    }

    /// Whether a suggestion has deeper children
    private func hasChildren(_ name: String) -> Bool {
        if isSearchMode {
            return allSearchPaths.contains { $0.hasPrefix(name + "/") }
        }
        guard let root = navRoot else { return true } // roots always expandable
        let sub = navSubPrefix
        let full = sub.isEmpty ? name : "\(sub)/\(name)"
        // Check pre-scanned data first
        if availableSubfolders.contains(where: { $0.hasPrefix(full + "/") }) {
            return true
        }
        // Fallback: live filesystem check for folders beyond scan depth
        let dirURL = root.url.appendingPathComponent(full)
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return false }
        return contents.contains {
            (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        }
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Parent picker banner (stage 2 of search/rootless creation)
            if case .pickingParent(let newFolderPath) = creationStage {
                pickingParentBanner(newFolderPath: newFolderPath)
            }

            // Input row
            HStack(spacing: 8) {
                Text(">")
                    .font(.system(size: 15, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)

                PathTextField(
                    text: $inputText,
                    selectAllTrigger: selectAllTrigger,
                    caretToEndTrigger: caretToEndTrigger,
                    caretVisible: highlightedIndex < 0,
                    onTab: handleTab,
                    onEscape: handleEscape,
                    onArrowUp: { handleArrowUp() },
                    onArrowDown: { handleArrowDown() },
                    onArrowLeft: { handleArrowLeftIfHighlighted() },
                    onArrowRight: { handleArrowRightIfHighlighted() },
                    onReturn: handleReturn
                )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(
                        highlightedIndex < 0 ? Color.accentColor.opacity(0.5) : Color.clear,
                        lineWidth: 1
                    )
            )

            // Confirmation block replaces everything when confirming
            if case .confirming(let newFolderPath, let rootID, let parentSub) = creationStage,
               let root = folders.first(where: { $0.id == rootID }) {
                confirmationRow(newFolderPath: newFolderPath, root: root, parentSub: parentSub)
            } else if !filteredSuggestions.isEmpty || pendingCreation != nil {
                // Suggestions list (sliding window of visibleRows) with optional create row
                let pending = pendingCreation
                let createOnTop: Bool = {
                    guard let p = pending else { return false }
                    if case .nav = p { return true }
                    return false
                }()
                let createOnBottom: Bool = {
                    guard let p = pending else { return false }
                    if case .nav = p { return false }
                    return true
                }()

                VStack(alignment: .leading, spacing: 0) {
                    if createOnTop, let p = pending {
                        createFolderRow(p, highlighted: isCreateRowImminent)
                    }

                    if !filteredSuggestions.isEmpty {
                        let all = filteredSuggestions
                        let window = visibleWindow(count: all.count)
                        if window.lowerBound > 0 {
                            HStack {
                                Spacer()
                                Text("↑ \(window.lowerBound) de plus")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                Spacer()
                            }
                            .padding(.vertical, 2)
                        }
                        ForEach(Array(window), id: \.self) { index in
                            suggestionRow(path: all[index], index: index)
                        }
                        if window.upperBound < all.count {
                            HStack {
                                Spacer()
                                Text("↓ \(all.count - window.upperBound) de plus")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                Spacer()
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    if createOnBottom, let p = pending {
                        createFolderRow(p, highlighted: isCreateRowImminent)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            // Error or hints
            if let error = createError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                .padding(.top, 2)
            } else {
                HStack(spacing: 12) {
                    if isSearchMode {
                        hintBadge("/", label: "naviguer")
                    } else {
                        hintBadge("←→↑↓", label: "naviguer")
                    }
                    hintBadge("Tab", label: "compléter")
                    hintBadge("↵", label: "confirmer")
                    hintBadge("Esc", label: "annuler")
                }
                .padding(.top, 2)
            }
        }
        .onAppear {
            originalRootID = selectedRootID
            originalSubfolder = selectedSubfolder

            // Build search index from all roots
            var paths: [String] = []
            for folder in folders {
                paths.append(folder.name)
                for sub in scanSubfolders(at: folder.url, maxDepth: 4) {
                    paths.append("\(folder.name)/\(sub)")
                }
            }
            allSearchPaths = paths

            // Init mode
            if startInSearchMode {
                inputText = ""
            } else if let root = folders.first(where: { $0.id == selectedRootID }) {
                inputText = selectedSubfolder.isEmpty
                    ? "/\(root.name)/"
                    : "/\(root.name)/\(selectedSubfolder)"
                currentRootID = root.id
                availableSubfolders = scanSubfolders(at: root.url, maxDepth: 4)
            } else {
                inputText = "/"
            }
        }
        .onChange(of: highlightedIndex) { oldValue, newValue in
            // Transition dropdown → field: collapse caret at end of text
            if oldValue >= 0 && newValue < 0 {
                caretToEndTrigger &+= 1
            }
        }
        .onChange(of: inputText) {
            createError = nil
            // Silo transition: any user typing while the dropdown has focus returns to the field.
            // Programmatic mutations (tab completion, arrow nav) set `suppressHighlightReset` to opt out.
            if suppressHighlightReset {
                suppressHighlightReset = false
            } else if highlightedIndex >= 0 {
                highlightedIndex = -1
            }
            // If the user types while confirming, bail out of the confirmation
            if case .confirming = creationStage {
                creationStage = .idle
            }
            if !isSearchMode {
                let newRootID = navRoot?.id
                if newRootID != currentRootID {
                    currentRootID = newRootID
                    if let root = navRoot {
                        availableSubfolders = scanSubfolders(at: root.url, maxDepth: 4)
                    } else {
                        availableSubfolders = []
                    }
                }
            }
        }
    }

    // MARK: - Create Folder Row

    /// Computes the label + display path for the creation row without using @ViewBuilder control flow.
    private func createRowContent(for pending: PendingCreation) -> (label: String, displayPath: String) {
        switch pending {
        case .nav(let rootID, let path):
            if let root = folders.first(where: { $0.id == rootID }) {
                let count = foldersToCreateCount(path: path, root: root)
                let label = count > 1 ? "Créer les dossiers" : "Créer le dossier"
                return (label, newFolderDisplayPath(path, root: root))
            }
            return ("Créer le dossier", path)
        case .search(let path), .rootless(let path):
            return ("Créer « \(path) »", path)
        }
    }

    /// Renders the appropriate creation row for the current `pendingCreation`.
    /// In nav mode it appears above suggestions; in search/rootless it appears below.
    @ViewBuilder
    private func createFolderRow(_ pending: PendingCreation, highlighted: Bool) -> some View {
        let content = createRowContent(for: pending)
        let label = content.label
        let displayPath = content.displayPath

        Button(action: { handleCreateRowActivation() }) {
            HStack(spacing: 8) {
                Image(systemName: "folder.badge.plus")
                    .font(.caption)
                    .foregroundStyle(.white)
                    .frame(width: 16)

                Text(displayPath)
                    .font(.system(.subheadline, design: .monospaced, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Spacer()

                HStack(spacing: 4) {
                    Text("↵")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 4))
                    Text(label)
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(.white)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                highlighted
                    ? Color.accentColor.opacity(0.75)
                    : Color.white.opacity(0.08)
            )
        }
        .buttonStyle(.plain)
    }

    /// Inline confirmation block shown when a creation target is locked in.
    @ViewBuilder
    private func confirmationRow(newFolderPath: String, root: DestinationFolder, parentSub: String) -> some View {
        let fullDisplay = parentSub.isEmpty
            ? "/\(root.name)/\(newFolderPath)"
            : "/\(root.name)/\(parentSub)/\(newFolderPath)"
        let segmentCount = newFolderPath.split(separator: "/").count
        let verb = segmentCount > 1 ? "les dossiers" : "le dossier"

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "questionmark.folder.fill")
                    .font(.caption)
                    .foregroundStyle(.white)
                    .frame(width: 16)
                Text("Créer \(verb) ici ?")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
            }
            Text(fullDisplay)
                .font(.system(.subheadline, design: .monospaced, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(2)
                .padding(.leading, 24)
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Text("↵")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.25), in: RoundedRectangle(cornerRadius: 4))
                    Text("Confirmer").font(.caption.weight(.medium))
                }
                HStack(spacing: 4) {
                    Text("Esc")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                    Text("Annuler").font(.caption.weight(.medium))
                }
                Spacer()
            }
            .foregroundStyle(.white)
            .padding(.leading, 24)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    /// Banner displayed above the input when picking a parent for a pending creation.
    @ViewBuilder
    private func pickingParentBanner(newFolderPath: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "folder.badge.plus")
                .font(.caption)
                .foregroundStyle(.white)
            Text("Créer « \(newFolderPath) » dans…")
                .font(.caption.weight(.medium))
                .foregroundStyle(.white)
            Spacer()
            Text("Esc annuler")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
    }

    /// Returns only the folder names that need to be created under `root` (strips existing prefix)
    private func newFolderDisplayPath(_ fullPath: String, root: DestinationFolder) -> String {
        let components = fullPath.split(separator: "/")
        var existing = root.url
        var newParts: [String] = []
        for component in components {
            let next = existing.appendingPathComponent(String(component))
            if FileManager.default.fileExists(atPath: next.path) {
                existing = next
            } else {
                newParts.append(String(component))
            }
        }
        return newParts.isEmpty ? fullPath : newParts.joined(separator: "/")
    }

    // MARK: - Suggestion Row

    @ViewBuilder
    private func suggestionRow(path: String, index: Int) -> some View {
        let isHighlighted = highlightIndex(forSuggestion: index) == highlightedIndex
        let tagColor = folderTagColor(for: path)

        Button(action: { clickSuggestion(path) }) {
            HStack(spacing: 8) {
                Image(systemName: "folder.fill")
                    .font(.caption)
                    .foregroundStyle(tagColor ?? (isHighlighted ? .white : .secondary))
                    .frame(width: 16)

                highlightedText(for: path)

                Spacer()

                if hasChildren(path) {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isHighlighted ? Color.accentColor.opacity(0.3) : Color.clear)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func highlightedText(for path: String) -> some View {
        if isSearchMode {
            multiWordHighlight(for: path)
        } else {
            let query = navQuery.lowercased()
            let displayPath = path.components(separatedBy: "/").last ?? path
            singleHighlight(displayPath: displayPath, query: query)
        }
    }

    /// Highlight a single query in a display string
    @ViewBuilder
    private func singleHighlight(displayPath: String, query: String) -> some View {
        if !query.isEmpty, let range = displayPath.range(of: query, options: .caseInsensitive) {
            let before = String(displayPath[displayPath.startIndex..<range.lowerBound])
            let match = String(displayPath[range])
            let after = String(displayPath[range.upperBound...])

            (Text(before).foregroundColor(.secondary) +
             Text(match).foregroundColor(.white).bold() +
             Text(after).foregroundColor(.secondary))
                .font(.system(.subheadline, design: .monospaced))
                .lineLimit(1)
        } else {
            Text(displayPath)
                .font(.system(.subheadline, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    /// Highlight multiple search words across path segments
    @ViewBuilder
    private func multiWordHighlight(for path: String) -> some View {
        let words = inputText.lowercased()
            .trimmingCharacters(in: .whitespaces)
            .split(separator: " ")
            .map { String($0) }
        let segments = path.components(separatedBy: "/")

        let result = segments.enumerated().reduce(Text("")) { acc, pair in
            let (idx, segment) = pair
            let separator = idx > 0 ? Text("/").foregroundColor(Color.secondary.opacity(0.4)) : Text("")
            let segLower = segment.lowercased()

            // Find the first matching word for this segment
            if let word = words.first(where: { segLower.contains($0) }),
               let range = segLower.range(of: word) {
                let before = String(segment[segment.startIndex..<range.lowerBound])
                let match = String(segment[range])
                let after = String(segment[range.upperBound...])
                return acc + separator +
                    Text(before).foregroundColor(.secondary) +
                    Text(match).foregroundColor(.white).bold() +
                    Text(after).foregroundColor(.secondary)
            } else {
                return acc + separator + Text(segment).foregroundColor(.secondary)
            }
        }

        result
            .font(.system(.subheadline, design: .monospaced))
            .lineLimit(1)
    }

    private func hintBadge(_ key: String, label: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 4))
            Text(label)
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: - Key Handlers

    private func handleTab() {
        let suggestions = filteredSuggestions
        guard !suggestions.isEmpty else { return }
        // Tab never completes the create row — fall back to first real suggestion
        let resolvedIdx: Int = {
            if let idx = suggestionIndex(forHighlight: highlightedIndex), idx >= 0, idx < suggestions.count {
                return idx
            }
            return 0
        }()
        let match = suggestions[resolvedIdx]

        if isSearchMode {
            // Switch to nav mode with this path
            inputText = "/" + match + (hasChildren(match) ? "/" : "")
        } else if navRoot == nil {
            // Root level: complete root name
            inputText = "/" + match + "/"
        } else {
            // Subfolder level
            let sub = navSubPrefix
            let full = sub.isEmpty ? match : "\(sub)/\(match)"
            inputText = "/\(navRoot!.name)/\(full)" + (hasChildren(match) ? "/" : "")
        }
        highlightedIndex = -1
    }

    private func handleEscape() {
        // Step back through creation stages rather than closing the panel
        switch creationStage {
        case .confirming:
            creationStage = .idle
            createError = nil
            return
        case .pickingParent:
            creationStage = .idle
            createError = nil
            // Restore the input that triggered the creation, selected so the user can retype or re-confirm
            suppressHighlightReset = true
            inputText = preParentPickerInput
            highlightedIndex = -1
            selectAllTrigger &+= 1
            return
        case .idle:
            break
        }
        selectedRootID = originalRootID
        selectedSubfolder = originalSubfolder
        if let onCancel {
            onCancel()
        } else {
            onExit()
        }
    }

    /// Called when the create row itself is activated (click or Enter while highlighted).
    private func handleCreateRowActivation() {
        guard let pending = pendingCreation else { return }
        createError = nil
        switch pending {
        case .nav(let rootID, let subPath):
            // Parent is the deepest existing ancestor inside the root
            guard let root = folders.first(where: { $0.id == rootID }) else { return }
            let (parentSub, newFolder) = splitExistingParent(path: subPath, root: root)
            creationStage = .confirming(
                newFolderPath: newFolder,
                parentRootID: root.id,
                parentSub: parentSub
            )
        case .search(let path), .rootless(let path):
            // Need to pick a parent — enter picker mode
            preParentPickerInput = inputText
            creationStage = .pickingParent(newFolderPath: path)
            suppressHighlightReset = true
            inputText = "/"
            highlightedIndex = -1
        }
    }

    /// Splits a nav-mode creation subPath into (existingParentSub, newFolderPath).
    /// For `/Work/a/b/c` where `Work/a` exists: returns ("a", "b/c").
    private func splitExistingParent(path: String, root: DestinationFolder) -> (parentSub: String, newFolder: String) {
        let components = path.split(separator: "/").map(String.init)
        var existing = root.url
        var existingParts: [String] = []
        var idx = 0
        for component in components {
            let next = existing.appendingPathComponent(component)
            if FileManager.default.fileExists(atPath: next.path) {
                existing = next
                existingParts.append(component)
                idx += 1
            } else {
                break
            }
        }
        let newParts = Array(components[idx...])
        let parentSub = existingParts.joined(separator: "/")
        let newFolder = newParts.joined(separator: "/")
        return (parentSub, newFolder.isEmpty ? path : newFolder)
    }

    private func handleReturn() {
        createError = nil

        // Stage: confirming — Enter performs the actual creation
        if case .confirming(let newFolderPath, let rootID, let parentSub) = creationStage {
            guard let root = folders.first(where: { $0.id == rootID }) else { return }
            performCreation(newFolderPath: newFolderPath, root: root, parentSub: parentSub)
            return
        }

        // Stage: picking parent — Enter locks in the current target as confirming
        if case .pickingParent(let newFolderPath) = creationStage {
            lockParentForPickedCreation(newFolderPath: newFolderPath)
            return
        }

        // Stage: idle — dispatch by silo
        if highlightedIndex >= 0 {
            handleReturnInDropdown()
        } else {
            handleReturnInField()
        }
    }

    /// Enter in the dropdown silo:
    /// - Create row highlighted → activate creation flow
    /// - Existing suggestion highlighted → select as destination
    private func handleReturnInDropdown() {
        if isCreateRowHighlighted {
            handleCreateRowActivation()
            return
        }
        guard let suggIdx = suggestionIndex(forHighlight: highlightedIndex) else { return }
        let suggestions = filteredSuggestions
        guard suggIdx >= 0, suggIdx < suggestions.count else { return }
        let match = suggestions[suggIdx]

        if isSearchMode {
            confirmFullPath(match)
            return
        }
        if let root = navRoot {
            let sub = navSubPrefix
            let full = sub.isEmpty ? match : "\(sub)/\(match)"
            selectedRootID = root.id
            selectedSubfolder = full
            onExit()
        } else if let folder = folders.first(where: { $0.name == match }) {
            selectedRootID = folder.id
            selectedSubfolder = ""
            onExit()
        }
    }

    /// Enter in the field silo:
    /// - If the typed path resolves to an existing folder → select as destination
    /// - Else if a `pendingCreation` is detected → trigger creation flow
    /// - Else no-op
    private func handleReturnInField() {
        // Nav mode: try to resolve the typed path to an existing folder
        if !isSearchMode {
            if let (root, sub) = resolveTypedPathToExistingFolder() {
                selectedRootID = root.id
                selectedSubfolder = sub
                onExit()
                return
            }
        }
        // Otherwise, if the input describes a creation intent, enter the create flow
        if pendingCreation != nil {
            handleCreateRowActivation()
        }
    }

    /// Tries to resolve `inputText` to `(root, subPath)` pointing to an existing folder.
    /// Returns nil if the typed text doesn't describe a valid existing folder.
    private func resolveTypedPathToExistingFolder() -> (root: DestinationFolder, sub: String)? {
        guard !isSearchMode else { return nil }
        guard let root = navRoot else { return nil }
        let sub = navSubPrefix
        let query = navQuery
        // Current directory: `/Root/sub/` (trailing slash, empty query)
        if query.isEmpty {
            let url = sub.isEmpty ? root.url : root.url.appendingPathComponent(sub)
            return FileManager.default.fileExists(atPath: url.path) ? (root, sub) : nil
        }
        // Typed query as part of the path
        let trimmed = query.hasSuffix("/") ? String(query.dropLast()) : query
        let full = sub.isEmpty ? trimmed : "\(sub)/\(trimmed)"
        let url = root.url.appendingPathComponent(full)
        if availableSubfolders.contains(full) || FileManager.default.fileExists(atPath: url.path) {
            return (root, full)
        }
        return nil
    }

    /// During `.pickingParent`, resolve the current target (highlighted suggestion or current dir)
    /// into a parent and transition to `.confirming`.
    private func lockParentForPickedCreation(newFolderPath: String) {
        // Highlighted real suggestion wins
        if let suggIdx = suggestionIndex(forHighlight: highlightedIndex),
           suggIdx >= 0, suggIdx < filteredSuggestions.count {
            let match = filteredSuggestions[suggIdx]
            if isSearchMode {
                // Search mode: "rootName/sub/..."
                let parts = match.split(separator: "/", maxSplits: 1).map(String.init)
                guard let rootName = parts.first,
                      let root = folders.first(where: { $0.name.lowercased() == rootName.lowercased() })
                else { return }
                let parentSub = parts.count > 1 ? parts[1] : ""
                creationStage = .confirming(
                    newFolderPath: newFolderPath,
                    parentRootID: root.id,
                    parentSub: parentSub
                )
                return
            }
            // Nav mode with a known root
            if let root = navRoot {
                let sub = navSubPrefix
                let full = sub.isEmpty ? match : "\(sub)/\(match)"
                creationStage = .confirming(
                    newFolderPath: newFolderPath,
                    parentRootID: root.id,
                    parentSub: full
                )
                return
            }
            // Nav mode at root level — suggestion is a root name
            if let folder = folders.first(where: { $0.name == match }) {
                creationStage = .confirming(
                    newFolderPath: newFolderPath,
                    parentRootID: folder.id,
                    parentSub: ""
                )
                return
            }
            return
        }

        // No highlight: confirm current directory in nav mode
        if !isSearchMode, let root = navRoot {
            creationStage = .confirming(
                newFolderPath: newFolderPath,
                parentRootID: root.id,
                parentSub: navSubPrefix
            )
            return
        }
    }

    /// Actually creates the folder(s) and exits.
    private func performCreation(newFolderPath: String, root: DestinationFolder, parentSub: String) {
        let normalizedNew = newFolderPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !normalizedNew.isEmpty else {
            createError = "Nom de dossier invalide"
            return
        }
        let fullSub = parentSub.isEmpty ? normalizedNew : "\(parentSub)/\(normalizedNew)"
        let dirURL = root.url.appendingPathComponent(fullSub)

        // If already exists, just select it
        if FileManager.default.fileExists(atPath: dirURL.path) {
            selectedRootID = root.id
            selectedSubfolder = fullSub
            onExit()
            return
        }

        do {
            try FileManager.default.createDirectory(
                at: dirURL,
                withIntermediateDirectories: true,
                attributes: nil
            )
            NSSound(named: "Blow")?.play()
            selectedRootID = root.id
            selectedSubfolder = fullSub
            onExit()
        } catch {
            createError = error.localizedDescription
        }
    }

    /// Click = always select and close the dropdown
    private func clickSuggestion(_ path: String) {
        // During parent picker: clicking a suggestion locks it in as parent and moves to confirm.
        if case .pickingParent(let newFolderPath) = creationStage {
            // Simulate selection via the highlighted-based resolver: set highlight to this row
            if let idx = filteredSuggestions.firstIndex(of: path) {
                highlightedIndex = highlightIndex(forSuggestion: idx)
                lockParentForPickedCreation(newFolderPath: newFolderPath)
            }
            return
        }
        if isSearchMode {
            confirmFullPath(path)
            return
        }
        if navRoot == nil {
            if let folder = folders.first(where: { $0.name == path }) {
                selectedRootID = folder.id
                selectedSubfolder = ""
                onExit()
            }
        } else {
            let sub = navSubPrefix
            let full = sub.isEmpty ? path : "\(sub)/\(path)"
            selectedRootID = navRoot!.id
            selectedSubfolder = full
            onExit()
        }
    }

    private func selectSuggestion(_ path: String) {
        if isSearchMode {
            if hasChildren(path) {
                inputText = "/" + path + "/"
                highlightedIndex = -1
            } else {
                confirmFullPath(path)
            }
            return
        }

        // Nav mode
        if navRoot == nil {
            inputText = "/" + path + "/"
            highlightedIndex = -1
        } else {
            let sub = navSubPrefix
            let full = sub.isEmpty ? path : "\(sub)/\(path)"
            if hasChildren(path) {
                inputText = "/\(navRoot!.name)/\(full)/"
                highlightedIndex = -1
            } else {
                selectedRootID = navRoot!.id
                selectedSubfolder = full
                onExit()
            }
        }
    }

    private func handleArrowLeftIfHighlighted() -> Bool {
        guard highlightedIndex >= 0, !isSearchMode else { return false }
        var text = inputText
        if text.hasSuffix("/") { text = String(text.dropLast()) }
        if let lastSlash = text.lastIndex(of: "/") {
            text = String(text[...lastSlash])
        } else {
            text = ""
        }
        suppressHighlightReset = true
        inputText = text
        highlightedIndex = 0
        return true
    }

    private func handleArrowRightIfHighlighted() -> Bool {
        guard highlightedIndex >= 0 else { return false }
        // Create row doesn't navigate into children
        if isCreateRowHighlighted { return false }
        let suggestions = filteredSuggestions
        guard let suggIdx = suggestionIndex(forHighlight: highlightedIndex),
              suggIdx < suggestions.count else { return false }
        let match = suggestions[suggIdx]

        if isSearchMode {
            if hasChildren(match) {
                suppressHighlightReset = true
                inputText = "/" + match + "/"
                highlightedIndex = 0
            } else {
                confirmFullPath(match)
            }
            return true
        }

        // Nav mode — if no children, select this folder and stay in field
        if !hasChildren(match) {
            if let root = navRoot {
                let sub = navSubPrefix
                let full = sub.isEmpty ? match : "\(sub)/\(match)"
                selectedRootID = root.id
                selectedSubfolder = full
                suppressHighlightReset = true
                inputText = "/\(root.name)/\(full)/"
            } else if let folder = folders.first(where: { $0.name == match }) {
                selectedRootID = folder.id
                selectedSubfolder = ""
                suppressHighlightReset = true
                inputText = "/\(folder.name)/"
            }
            highlightedIndex = 0
            return true
        }
        suppressHighlightReset = true
        if navRoot == nil {
            inputText = "/" + match + "/"
        } else {
            let sub = navSubPrefix
            let full = sub.isEmpty ? match : "\(sub)/\(match)"
            inputText = "/\(navRoot!.name)/\(full)/"
        }
        highlightedIndex = 0
        return true
    }

    // MARK: - Highlight helpers (suggestions + optional create row)

    /// Position of the create row in the unified highlight order, or nil if not visible.
    /// Nav mode → top (index 0). Search/rootless → bottom (after suggestions).
    private var createRowHighlightIndex: Int? {
        guard let pending = pendingCreation else { return nil }
        switch pending {
        case .nav: return 0
        case .search, .rootless: return filteredSuggestions.count
        }
    }

    /// Total number of highlightable items (suggestions + optional create row)
    private var totalHighlightCount: Int {
        filteredSuggestions.count + (pendingCreation != nil ? 1 : 0)
    }

    /// Converts a suggestion's position (0-based in `filteredSuggestions`) to its highlight index.
    private func highlightIndex(forSuggestion idx: Int) -> Int {
        if case .nav = pendingCreation { return idx + 1 }
        return idx
    }

    /// Converts a highlight index into a suggestion position, or nil if it's the create row / invalid.
    private func suggestionIndex(forHighlight idx: Int) -> Int? {
        guard idx >= 0, idx < totalHighlightCount else { return nil }
        if idx == createRowHighlightIndex { return nil }
        if case .nav = pendingCreation { return idx - 1 }
        return idx
    }

    private var isCreateRowHighlighted: Bool {
        guard let createIdx = createRowHighlightIndex else { return false }
        return highlightedIndex == createIdx
    }

    /// Visual highlight for the create row: true when it's the current dropdown highlight,
    /// OR when focus is in the field and Enter would activate it (i.e. `pendingCreation != nil`).
    private var isCreateRowImminent: Bool {
        if isCreateRowHighlighted { return true }
        if highlightedIndex < 0, pendingCreation != nil { return true }
        return false
    }

    /// ↓ from field enters the dropdown at index 0. Within the dropdown, clamps at bottom.
    /// Returns true if the event was consumed.
    @discardableResult
    private func handleArrowDown() -> Bool {
        let count = totalHighlightCount
        guard count > 0 else { return false }
        if highlightedIndex < 0 {
            // Silo transition: field → dropdown top
            highlightedIndex = 0
            return true
        }
        // In dropdown: clamp at last (no wraparound)
        if highlightedIndex < count - 1 {
            highlightedIndex += 1
        }
        return true
    }

    /// ↑ from field does nothing (lets NSTextField move the caret). ↑ from dropdown index 0 returns
    /// focus to the field. Otherwise moves up one.
    @discardableResult
    private func handleArrowUp() -> Bool {
        if highlightedIndex < 0 {
            // In field — let NSTextField handle (cursor move)
            return false
        }
        if highlightedIndex == 0 {
            highlightedIndex = -1 // silo transition: dropdown top → field
            return true
        }
        highlightedIndex -= 1
        return true
    }

    // MARK: - Helpers

    /// Returns the range of indices to display based on highlight position
    private func visibleWindow(count: Int) -> Range<Int> {
        if count <= visibleRows { return 0..<count }
        let center = max(highlightedIndex, 0)
        let half = visibleRows / 2
        var start = center - half
        if start < 0 { start = 0 }
        if start + visibleRows > count { start = count - visibleRows }
        return start..<(start + visibleRows)
    }

    private func confirmFullPath(_ fullPath: String) {
        let parts = fullPath.split(separator: "/", maxSplits: 1)
        guard let rootName = parts.first,
              let root = folders.first(where: { $0.name.lowercased() == String(rootName).lowercased() })
        else { return }
        selectedRootID = root.id
        selectedSubfolder = parts.count > 1 ? String(parts[1]) : ""
        onExit()
    }

    private func scanSubfolders(at root: URL, maxDepth: Int) -> [String] {
        var results: [String] = []
        let fm = FileManager.default

        func scan(directory: URL, relativePath: String, depth: Int) {
            guard depth < maxDepth else { return }
            guard let contents = try? fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { return }

            for item in contents.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
                guard let values = try? item.resourceValues(forKeys: [.isDirectoryKey]),
                      values.isDirectory == true else { continue }
                let path = relativePath.isEmpty
                    ? item.lastPathComponent
                    : "\(relativePath)/\(item.lastPathComponent)"
                results.append(path)
                scan(directory: item, relativePath: path, depth: depth + 1)
            }
        }

        scan(directory: root, relativePath: "", depth: 0)
        return results
    }
}
