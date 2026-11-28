import Foundation

/// A monotonic start-sequence gate. The screen and any caller side effects stay outside the timer.
@MainActor
struct RecordingCountdown {
    enum Phase: String, CaseIterable {
        case one = "1"
        case two = "2"
        case three = "3"
        case start = "START"

        var displayText: String { rawValue }
        var duration: Duration { self == .start ? .milliseconds(500) : .seconds(1) }
        var statusText: String { self == .start ? "Starting…" : "Get ready… \(displayText)" }
        var accessibilityLabel: String {
            self == .start ? "Recording starting" : "Recording start sequence, \(displayText) of 3"
        }
    }

    typealias Instant = ContinuousClock.Instant
    private let now: () -> Instant
    private let sleepUntil: (Instant) async throws -> Void

    init(now: @escaping () -> Instant = { ContinuousClock.now },
         sleepUntil: @escaping (Instant) async throws -> Void = { deadline in
             try await ContinuousClock().sleep(until: deadline, tolerance: .zero)
         }) {
        self.now = now
        self.sleepUntil = sleepUntil
    }

    func run(show: (Phase) -> Void) async throws {
        var deadline: Instant?
        for phase in Phase.allCases {
            try Task.checkCancellation()
            show(phase)
            // Every phase gets its full visible hold, including after a late wake or rendering
            // delay. Keep the deadlines monotonic without rushing through overdue phases.
            let presentedAt = now()
            let nextDeadline = max(deadline ?? presentedAt, presentedAt).advanced(by: phase.duration)
            deadline = nextDeadline
            try await sleepUntil(nextDeadline)
            try Task.checkCancellation()
        }
    }
}
