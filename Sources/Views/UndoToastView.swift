import SwiftUI

struct UndoToastView: View {
    @ObservedObject var undoManager: ActionUndoManager
    @ObservedObject private var settings = SettingsStore.shared

    private var undoLabel: String {
        guard let action = undoManager.currentAction, action.fileCount > 1 else {
            return L10n.undo
        }
        return L10n.undoWithCount(action.fileCount)
    }

    var body: some View {
        Button(action: { undoManager.performUndo() }) {
            HStack(spacing: 10) {
                // Circular countdown gauge
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.15), lineWidth: 2.5)
                        .frame(width: 20, height: 20)

                    Circle()
                        .trim(from: 0, to: undoManager.progress)
                        .stroke(Color.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .frame(width: 20, height: 20)
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1.0 / 60.0), value: undoManager.progress)
                }

                Text(undoLabel)
                    .font(.system(.subheadline, design: .rounded, weight: .medium))

                Text("⌘Z")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.black, in: Capsule())
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
        .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
    }
}
