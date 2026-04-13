import SwiftUI

extension Color {
    /// Finder tag color for a URL (returns `nil` if no tag or tag name unknown).
    /// Matches both the English and French localized tag names that macOS writes
    /// on disk depending on the user's system language.
    static func finderTag(for url: URL) -> Color? {
        guard let values = try? url.resourceValues(forKeys: [.tagNamesKey]),
              let tags = values.tagNames,
              let first = tags.first else { return nil }
        switch first {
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
}
