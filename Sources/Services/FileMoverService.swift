import AppKit
import Foundation

enum FileMoverService {

    @discardableResult
    static func move(_ source: URL, to destinationFolder: URL, playSound: Bool = true) throws -> URL {
        guard FileManager.default.fileExists(atPath: destinationFolder.path) else {
            throw MoveError.destinationNotFound(destinationFolder.path)
        }

        let destination = uniqueDestination(
            for: destinationFolder.appendingPathComponent(source.lastPathComponent)
        )

        try FileManager.default.moveItem(at: source, to: destination)

        if playSound {
            NSSound(named: "Submarine")?.play()
        }

        return destination
    }

    @discardableResult
    static func moveAndRename(_ source: URL, to destinationFolder: URL, newName: String, playSound: Bool = true) throws -> URL {
        guard FileManager.default.fileExists(atPath: destinationFolder.path) else {
            throw MoveError.destinationNotFound(destinationFolder.path)
        }

        let destination = uniqueDestination(
            for: destinationFolder.appendingPathComponent(newName)
        )

        try FileManager.default.moveItem(at: source, to: destination)

        if playSound {
            NSSound(named: "Submarine")?.play()
        }

        return destination
    }

    private static func uniqueDestination(for url: URL) -> URL {
        guard FileManager.default.fileExists(atPath: url.path) else { return url }

        let name = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        let parent = url.deletingLastPathComponent()
        var counter = 2

        while true {
            let candidate: URL
            if ext.isEmpty {
                candidate = parent.appendingPathComponent("\(name) (\(counter))")
            } else {
                candidate = parent.appendingPathComponent("\(name) (\(counter)).\(ext)")
            }
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            counter += 1
        }
    }
}

enum MoveError: LocalizedError {
    case destinationNotFound(String)

    var errorDescription: String? {
        switch self {
        case .destinationNotFound(let path):
            return "Le dossier de destination n'existe plus : \(path)"
        }
    }
}
