import AppKit
import Combine

@MainActor
class ActionUndoManager: ObservableObject {
    static let shared = ActionUndoManager()

    @Published var currentAction: UndoableAction?
    @Published var progress: CGFloat = 1.0 // 1.0 → 0.0

    private let duration: TimeInterval = 5.0
    private var timer: AnyCancellable?
    private var startDate: Date?

    func registerAction(_ action: UndoableAction) {
        // Cancel any previous countdown
        timer?.cancel()
        currentAction = action
        progress = 1.0
        startDate = Date()

        timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.tick()
            }
    }

    func performUndo() {
        guard let action = currentAction else { return }
        timer?.cancel()
        timer = nil

        do {
            try action.undo()
            NSSound(named: "Funk")?.play()
        } catch {
            let alert = NSAlert()
            alert.messageText = "Impossible d'annuler"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .critical
            alert.runModal()
        }

        currentAction = nil
        progress = 0
        PanelController.shared.dismissUndoToast()
    }

    private func tick() {
        guard let startDate else { return }
        let elapsed = Date().timeIntervalSince(startDate)
        let remaining = max(0, 1.0 - elapsed / duration)
        progress = remaining

        if remaining <= 0 {
            expire()
        }
    }

    private func expire() {
        timer?.cancel()
        timer = nil
        currentAction = nil
        progress = 0
        PanelController.shared.dismissUndoToast()
    }
}
