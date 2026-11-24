import Foundation

/// A monotonic three-second gate. The screen and any caller side effects stay outside the timer.
@MainActor
struct RecordingCountdown {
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

    func run(show: (Int) -> Void) async throws {
        var deadline: Instant?
        for remaining in (1...3).reversed() {
            try Task.checkCancellation()
            show(remaining)
            // Begin timing after the first digit is presented. Absolute deadlines prevent
            // later rendering and scheduler delays from accumulating across the three waits.
            let nextDeadline = (deadline ?? now()).advanced(by: .seconds(1))
            deadline = nextDeadline
            try await sleepUntil(nextDeadline)
            try Task.checkCancellation()
        }
    }
}
