import SwiftUI

struct ConversationLine: Identifiable {
    let id = UUID()
    let text: String
}

@MainActor @Observable
final class ConversationManager {
    /// Only one line visible at a time. When a new line comes in, the previous
    /// slides up and off the screen as the new one slides in from below.
    var lines: [ConversationLine] = []
    let maxVisibleLines = 1

    private weak var state: AvaState?
    private var streamTask: Task<Void, Never>?

    /// Seconds between idle chatter picks. Longer than the old demo value so
    /// the app doesn't feel spammy in real use. Event triggers (goalCompleted,
    /// streakBroken, etc.) fire immediately and reset the idle timer.
    private let idleIntervalRange: ClosedRange<Int> = 20...45

    init() {}

    /// Link the conversation system to the state it reacts to. Must be called
    /// before `startCycle()`.
    func connect(state: AvaState) {
        self.state = state
    }

    func startCycle() {
        streamTask?.cancel()
        streamTask = Task { await runStream() }

        // Opening line uses the `.appOpened` trigger once, immediately.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            show(text: dialogLine(trigger: .appOpened))
        }
    }

    /// Push a triggered line immediately (e.g. `.goalCompleted("commit")`).
    /// Use this from the stat/goal engine when a meaningful event happens.
    func triggered(_ trigger: AvaDialog.Trigger) {
        show(text: dialogLine(trigger: trigger))
    }

    // MARK: - Internals

    private func dialogLine(trigger: AvaDialog.Trigger) -> String {
        guard let state else { return "..." }
        return AvaDialog.line(for: state, trigger: trigger)
    }

    private func show(text: String) {
        withAnimation(.easeInOut(duration: 0.55)) {
            lines.append(ConversationLine(text: text))
            while lines.count > maxVisibleLines {
                lines.removeFirst()
            }
        }
    }

    private func runStream() async {
        while !Task.isCancelled {
            let delay = Int.random(in: idleIntervalRange)
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            show(text: dialogLine(trigger: .idle))
        }
    }
}
