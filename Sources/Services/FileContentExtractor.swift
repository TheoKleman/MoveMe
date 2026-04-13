import AppKit
import Foundation
import PDFKit
import Vision

enum FileContentExtractor {

    /// Extracts a text preview from a file (first ~500 chars).
    /// Supports PDF, plain text, images (OCR + metadata), and common document formats.
    static func extractPreview(from url: URL, maxLength: Int = 500) -> String? {
        let ext = url.pathExtension.lowercased()

        switch ext {
        case "pdf":
            return extractPDF(url: url, maxLength: maxLength)
        case "txt", "md", "csv", "json", "xml", "html", "htm", "rtf",
             "log", "yaml", "yml", "toml", "ini", "conf", "cfg":
            return extractPlainText(url: url, maxLength: maxLength)
        case "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "keynote":
            return extractSpotlightText(url: url, maxLength: maxLength)
        case "png", "jpg", "jpeg", "gif", "heic", "heif", "tiff", "tif", "bmp", "webp":
            return extractImage(url: url, maxLength: maxLength)
        default:
            return nil
        }
    }

    // MARK: - PDF

    private static func extractPDF(url: URL, maxLength: Int) -> String? {
        guard let document = PDFDocument(url: url) else { return nil }

        var text = ""
        let pageCount = min(document.pageCount, 3)

        for i in 0..<pageCount {
            guard let page = document.page(at: i),
                  let pageText = page.string else { continue }
            text += pageText + " "
            if text.count >= maxLength { break }
        }

        return cleanAndTruncate(text, maxLength: maxLength)
    }

    // MARK: - Plain text

    private static func extractPlainText(url: URL, maxLength: Int) -> String? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }

        let chunk = data.prefix(maxLength * 2)
        guard let text = String(data: chunk, encoding: .utf8)
                ?? String(data: chunk, encoding: .isoLatin1) else { return nil }

        return cleanAndTruncate(text, maxLength: maxLength)
    }

    // MARK: - Spotlight metadata (Office/iWork docs)

    private static func extractSpotlightText(url: URL, maxLength: Int) -> String? {
        guard let mdItem = MDItemCreateWithURL(nil, url as CFURL) else { return nil }

        if let content = MDItemCopyAttribute(mdItem, kMDItemTextContent) as? String,
           !content.isEmpty {
            return cleanAndTruncate(content, maxLength: maxLength)
        }

        if let title = MDItemCopyAttribute(mdItem, kMDItemTitle) as? String {
            return cleanAndTruncate(title, maxLength: maxLength)
        }

        return nil
    }

    // MARK: - Images (OCR + EXIF metadata)

    private static func extractImage(url: URL, maxLength: Int) -> String? {
        var parts: [String] = []

        if let metadata = extractImageMetadata(url: url) {
            parts.append(metadata)
        }

        if let ocrText = extractOCR(url: url, maxLength: maxLength) {
            parts.append("Text in image: \(ocrText)")
        }

        guard !parts.isEmpty else { return nil }
        return cleanAndTruncate(parts.joined(separator: " | "), maxLength: maxLength)
    }

    private static func extractImageMetadata(url: URL) -> String? {
        guard let mdItem = MDItemCreateWithURL(nil, url as CFURL) else { return nil }

        var parts: [String] = []

        if let desc = MDItemCopyAttribute(mdItem, kMDItemDescription) as? String, !desc.isEmpty {
            parts.append("Description: \(desc)")
        }
        if let title = MDItemCopyAttribute(mdItem, kMDItemTitle) as? String, !title.isEmpty {
            parts.append("Title: \(title)")
        }

        if let city = MDItemCopyAttribute(mdItem, kMDItemCity) as? String {
            parts.append("Location: \(city)")
        }
        if let country = MDItemCopyAttribute(mdItem, kMDItemCountry) as? String {
            parts.append(country)
        }

        if let device = MDItemCopyAttribute(mdItem, kMDItemAcquisitionModel) as? String {
            parts.append("Device: \(device)")
        }

        if let date = MDItemCopyAttribute(mdItem, kMDItemContentCreationDate) as? Date {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            parts.append("Date: \(formatter.string(from: date))")
        }

        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: ", ")
    }

    private static func extractOCR(url: URL, maxLength: Int) -> String? {
        guard let image = NSImage(contentsOf: url),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.recognitionLanguages = ["fr", "en"]
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

        do {
            try handler.perform([request])
        } catch {
            return nil
        }

        guard let observations = request.results else { return nil }

        let text = observations
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: " ")

        guard !text.isEmpty else { return nil }
        return String(text.prefix(maxLength))
    }

    // MARK: - Helpers

    private static func cleanAndTruncate(_ text: String, maxLength: Int) -> String? {
        let cleaned = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty else { return nil }

        if cleaned.count <= maxLength {
            return cleaned
        }
        return String(cleaned.prefix(maxLength)) + "..."
    }
}
