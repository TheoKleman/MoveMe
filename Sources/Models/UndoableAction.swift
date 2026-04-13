import Foundation

struct UndoableAction {
    let moves: [(sourceURL: URL, destinationURL: URL)]

    /// Single-file convenience init (backwards compatible)
    init(sourceURL: URL, destinationURL: URL) {
        self.moves = [(sourceURL, destinationURL)]
    }

    /// Batch init
    init(moves: [(sourceURL: URL, destinationURL: URL)]) {
        self.moves = moves
    }

    var fileCount: Int { moves.count }

    func undo() throws {
        for move in moves.reversed() {
            try FileManager.default.moveItem(at: move.destinationURL, to: move.sourceURL)
        }
    }
}
