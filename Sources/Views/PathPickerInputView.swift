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

    // MARK: - Mode

    private var isSearchMode: Bool { !inputText.hasPrefix("/") }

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

    // MARK: - Unknown Path Detection

    /// Returns the subfolder path to create if the user typed a path that doesn't exist, nil otherwise.
    /// Only triggers in nav mode with a valid root.
    private var unknownPathToCreate: String? {
        guard !isSearchMode, let root = navRoot else { return nil }

        let sub = navSubPrefix
        let query = navQuery

        let fullPath: String
        if query.isEmpty {
            // User typed "/Root/NewFolder/" — trailing slash means they want to enter it
            guard !sub.isEmpty else { return nil } // "/Root/" is valid
            fullPath = sub
        } else {
            // User typed "/Root/NewFolder" (no trailing slash) — only if no suggestions match
            guard filteredSuggestions.isEmpty else { return nil }
            fullPath = sub.isEmpty ? query : "\(sub)/\(query)"
        }

        let dirURL = root.url.appendingPathComponent(fullPath)
        if FileManager.default.fileExists(atPath: dirURL.path) {
            return nil
        }
        return fullPath
    }

    /// Number of folder levels that need to be created
    private var foldersToCreateCount: Int {
        guard let path = unknownPathToCreate, let root = navRoot else { return 0 }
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
            // Input row
            HStack(spacing: 8) {
                Text(">")
                    .font(.system(size: 15, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)

                PathTextField(
                    text: $inputText,
                    onTab: handleTab,
                    onEscape: handleEscape,
                    onArrowUp: { moveHighlight(-1) },
                    onArrowDown: { moveHighlight(1) },
                    onArrowLeft: { handleArrowLeftIfHighlighted() },
                    onArrowRight: { handleArrowRightIfHighlighted() },
                    onDeleteSegment: handleDeleteSegment,
                    onReturn: handleReturn
                )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

            // Suggestions list (sliding window of visibleRows)
            if !filteredSuggestions.isEmpty || unknownPathToCreate != nil {
                VStack(alignment: .leading, spacing: 0) {
                    if let pathToCreate = unknownPathToCreate {
                        // Create folder row
                        createFolderRow(path: pathToCreate)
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
        .onChange(of: inputText) {
            createError = nil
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

    @ViewBuilder
    private func createFolderRow(path: String) -> some View {
        // Show only the new folder name(s) — the part that doesn't exist yet
        let displayPath = newFolderDisplayPath(path)
        let label = foldersToCreateCount > 1 ? "Créer les dossiers" : "Créer le dossier"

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
        .background(Color.accentColor.opacity(0.5))
    }

    /// Returns only the folder names that need to be created (strips existing prefix)
    private func newFolderDisplayPath(_ fullPath: String) -> String {
        guard let root = navRoot else { return fullPath }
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
        let isHighlighted = index == highlightedIndex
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
        let index = (highlightedIndex >= 0 && highlightedIndex < suggestions.count)
            ? highlightedIndex : 0
        let match = suggestions[index]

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
        selectedRootID = originalRootID
        selectedSubfolder = originalSubfolder
        if let onCancel {
            onCancel()
        } else {
            onExit()
        }
    }

    private func handleReturn() {
        createError = nil

        if isSearchMode {
            // Confirm highlighted search result
            let suggestions = filteredSuggestions
            if highlightedIndex >= 0, highlightedIndex < suggestions.count {
                confirmFullPath(suggestions[highlightedIndex])
            }
            return
        }

        // Nav mode — folder creation if path doesn't exist
        if let pathToCreate = unknownPathToCreate, let root = navRoot {
            let dirURL = root.url.appendingPathComponent(pathToCreate)
            do {
                try FileManager.default.createDirectory(
                    at: dirURL,
                    withIntermediateDirectories: true,
                    attributes: nil
                )
                NSSound(named: "Blow")?.play()

                // Select the newly created folder and close the picker
                selectedRootID = root.id
                selectedSubfolder = pathToCreate
                onExit()
            } catch {
                createError = error.localizedDescription
            }
            return
        }

        guard let root = navRoot else {
            // At root level, confirm highlighted
            let suggestions = filteredSuggestions
            if highlightedIndex >= 0, highlightedIndex < suggestions.count {
                if let folder = folders.first(where: { $0.name == suggestions[highlightedIndex] }) {
                    selectedRootID = folder.id
                    selectedSubfolder = ""
                    onExit()
                }
            }
            return
        }

        // Highlighted suggestion takes priority
        let suggestions = filteredSuggestions
        if highlightedIndex >= 0, highlightedIndex < suggestions.count {
            let match = suggestions[highlightedIndex]
            let sub = navSubPrefix
            let full = sub.isEmpty ? match : "\(sub)/\(match)"
            selectedRootID = root.id
            selectedSubfolder = full
            onExit()
            return
        }

        // Current directory (empty query = confirm current level)
        let query = navQuery
        if query.isEmpty {
            selectedRootID = root.id
            selectedSubfolder = navSubPrefix
            onExit()
            return
        }

        // Exact match on typed query — check pre-scanned data or live filesystem
        let trimmed = query.hasSuffix("/") ? String(query.dropLast()) : query
        let sub = navSubPrefix
        let full = sub.isEmpty ? trimmed : "\(sub)/\(trimmed)"
        let dirURL = root.url.appendingPathComponent(full)
        if availableSubfolders.contains(full) || FileManager.default.fileExists(atPath: dirURL.path) {
            selectedRootID = root.id
            selectedSubfolder = full
            onExit()
        }
    }

    /// Click = always select and close the dropdown
    private func clickSuggestion(_ path: String) {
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
        inputText = text
        highlightedIndex = 0
        return true
    }

    private func handleArrowRightIfHighlighted() -> Bool {
        guard highlightedIndex >= 0 else { return false }
        let suggestions = filteredSuggestions
        guard highlightedIndex < suggestions.count else { return false }
        let match = suggestions[highlightedIndex]

        if isSearchMode {
            if hasChildren(match) {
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
                inputText = "/\(root.name)/\(full)/"
            } else if let folder = folders.first(where: { $0.name == match }) {
                selectedRootID = folder.id
                selectedSubfolder = ""
                inputText = "/\(folder.name)/"
            }
            highlightedIndex = 0
            return true
        }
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

    private func handleDeleteSegment() -> Bool {
        guard inputText.hasSuffix("/") else { return false }
        var text = String(inputText.dropLast())
        if let lastSlash = text.lastIndex(of: "/") {
            text = String(text[...lastSlash])
        } else {
            text = ""
        }
        inputText = text
        highlightedIndex = -1
        return true
    }

    private func moveHighlight(_ delta: Int) {
        let count = filteredSuggestions.count
        guard count > 0 else { return }
        if highlightedIndex < 0 {
            highlightedIndex = delta > 0 ? 0 : count - 1
        } else {
            let next = highlightedIndex + delta
            if next < 0 {
                highlightedIndex = -1 // back to field
            } else {
                highlightedIndex = next % count
            }
        }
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
