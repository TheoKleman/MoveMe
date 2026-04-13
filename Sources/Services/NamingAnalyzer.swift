import Foundation

actor NamingAnalyzer {
    static let shared = NamingAnalyzer()

    /// Suggests new names for moved files based on naming patterns in the destination folder.
    /// Returns an array matching the input files — nil entries mean no suggestion for that file.
    func suggestNames(for files: [URL], inFolder folderURL: URL, model: String) async -> [String?] {
        var results: [String?] = []

        for file in files {
            let suggestion = await suggestSingleName(for: file, inFolder: folderURL, model: model)
            results.append(suggestion)
        }

        return results
    }

    // MARK: - Private

    private func suggestSingleName(for file: URL, inFolder folderURL: URL, model: String) async -> String? {
        let ext = file.pathExtension
        let existingNames = listSimilarFiles(in: folderURL, extension: ext, excluding: file.lastPathComponent)

        guard existingNames.count >= 2 else { return nil }

        // 60% threshold check: skip if files are too diverse (no dominant pattern likely)
        // We let the LLM handle pattern detection, but only if there are enough similar files
        let totalFiles = listAllFiles(in: folderURL, excluding: file.lastPathComponent)
        let sameExtRatio = Double(existingNames.count) / Double(max(totalFiles.count, 1))
        guard sameExtRatio >= 0.6 || existingNames.count >= 5 else { return nil }

        // macOS stores "/" as ":" in filenames — swap for the LLM prompt so it sees the real character
        let nameList = existingNames.prefix(15)
            .map { "\"\($0.replacingOccurrences(of: ":", with: "/"))\"" }
            .joined(separator: "\n")

        let contentPreview = FileContentExtractor.extractPreview(from: file, maxLength: 800)
            .map { String($0.prefix(800)) } ?? ""

        let originalStem = file.deletingPathExtension().lastPathComponent

        let prompt = """
        A folder contains these files:
        \(nameList)

        A new file is added to this folder. Its content: \(contentPreview)

        Rename this new file to match the folder's naming convention. Reply with ONLY the new filename, nothing else.

        New filename: "
        """

        do {
            let response = try await OllamaService.shared.generate(
                prompt: prompt, model: model, numPredict: 80, timeout: 30
            )

            // Clean up response: trim whitespace, quotes
            var suggested = response
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'`"))

            guard !suggested.isEmpty, suggested.count < 200 else { return nil }

            // Reject if LLM started explaining instead of giving a filename
            if suggested.contains("\n") {
                // Take only the first line
                suggested = suggested.components(separatedBy: "\n")[0]
                    .trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'`"))
            }

            guard !suggested.isEmpty else { return nil }

            // Strip extension if LLM included it
            let extSuffix = ".\(ext)"
            if suggested.lowercased().hasSuffix(extSuffix.lowercased()) {
                suggested = String(suggested.dropLast(extSuffix.count))
            }

            // Swap "/" back to ":" for the filesystem
            suggested = suggested.replacingOccurrences(of: "/", with: ":")

            if suggested.lowercased() == originalStem.lowercased() { return nil }

            return suggested
        } catch {
            return nil
        }
    }

    private func listSimilarFiles(in folder: URL, extension ext: String, excluding fileName: String) -> [String] {
        listAllFiles(in: folder, excluding: fileName)
            .filter { name in
                let nameExt = (name as NSString).pathExtension.lowercased()
                return ext.isEmpty || nameExt == ext.lowercased()
            }
    }

    private func listAllFiles(in folder: URL, excluding fileName: String) -> [String] {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        return contents
            .filter { url in
                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
                return !isDir && url.lastPathComponent != fileName
            }
            .map { $0.lastPathComponent }
            .sorted()
    }
}
