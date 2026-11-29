import Foundation
import XCTest
@testable import Horus

final class CameraEffectStateTests: XCTestCase {
    func testSnapshotIsStableAndResetClearsPublishedFrame() {
        let state = CameraEffectState()
        XCTAssertEqual(state.snapshot(), .hidden)
        let frame = CameraEffectFrame(level: 0.6, hostTime: 123)
        state.publish(frame)
        for _ in 0..<10 { XCTAssertEqual(state.snapshot(), frame) }
        state.reset()
        XCTAssertEqual(state.snapshot(), .hidden)
    }

    func testVisibilityGateRejectsPreparedFramesAfterOffAndRestoresQuietTipsOn() {
        let state = CameraEffectState()
        let preparedFrame = CameraEffectFrame(level: 0.9, hostTime: 12)
        state.setVisibilityEnabled(true)
        XCTAssertEqual(state.snapshot(), .quiet)
        state.publish(preparedFrame)
        state.setVisibilityEnabled(false)
        XCTAssertEqual(state.snapshot(), .hidden)
        state.publish(preparedFrame)
        XCTAssertEqual(state.snapshot(), .hidden, "An in-flight render must not restore the ring after Off")
        state.reset()
        state.publish(preparedFrame)
        XCTAssertEqual(state.snapshot(), .hidden, "Reset must not reopen a disabled publication gate")
        state.setVisibilityEnabled(true)
        XCTAssertEqual(state.snapshot(), .quiet)
        state.publish(preparedFrame)
        XCTAssertEqual(state.snapshot(), preparedFrame)
    }

    func testQuietAndHiddenAreDifferentEvenWithoutSpeech() {
        XCTAssertTrue(CameraEffectFrame.quiet.isVisible)
        XCTAssertFalse(CameraEffectFrame.hidden.isVisible)
        XCTAssertNotEqual(CameraEffectFrame.quiet, .hidden)
    }

    func testRendererOmitsHiddenFrameEvenAfterCachingVisibleQuietTips() {
        let renderer = CameraRingRenderer()
        let face = CGRect(x: 50, y: 50, width: 192, height: 192)
        XCTAssertNil(renderer.image(around: face, frame: .hidden))
        XCTAssertNotNil(renderer.image(around: face, frame: .quiet))
        XCTAssertNil(renderer.image(around: face, frame: .hidden))
    }

    func testFrameSanitizesInvalidAndOutOfRangeValues() {
        XCTAssertEqual(CameraEffectFrame(level: 3, hostTime: -1), CameraEffectFrame(level: 1, hostTime: 0))
        XCTAssertEqual(CameraEffectFrame(level: -1, hostTime: 10), CameraEffectFrame(level: 0, hostTime: 10))
        for value in [Double.nan, .infinity, -.infinity] {
            XCTAssertEqual(CameraEffectFrame(level: value, hostTime: value), .quiet)
        }
    }

    func testSpeechAttackAndReleaseFollowHostTime() {
        var envelope = VoiceActivityEnvelope()
        envelope.ingest(rms: 1, at: 10)
        XCTAssertEqual(envelope.frame(at: 10, microphoneEnabled: true).level, 0)
        let attack = envelope.frame(at: 10.04, microphoneEnabled: true)
        XCTAssertEqual(attack.level, 1 - exp(-1), accuracy: 0.000001)
        XCTAssertEqual(attack.hostTime, 10.04)
        envelope.ingest(rms: 0, at: 10.04)
        XCTAssertEqual(envelope.frame(at: 10.22, microphoneEnabled: true).level,
                       attack.level * exp(-1), accuracy: 0.000001)
    }

    func testBackgroundFloorStaysQuietAndVoiceAboveItReacts() {
        var envelope = VoiceActivityEnvelope()
        envelope.ingest(rms: pow(10, -51.0 / 20), at: 0)
        XCTAssertEqual(envelope.frame(at: 0.1, microphoneEnabled: true).level, 0)
        envelope.ingest(rms: pow(10, -30.0 / 20), at: 0.1)
        XCTAssertEqual(envelope.frame(at: 0.14, microphoneEnabled: true).level,
                       0.5 * (1 - exp(-1)), accuracy: 0.000001)
    }

    func testDisconnectedMicrophoneDecaysAfterStaleDeadlineWithoutMoreCallbacks() {
        var envelope = VoiceActivityEnvelope()
        envelope.ingest(rms: 1, at: 0)
        let peak = 1 - exp(-0.18 / 0.04)
        XCTAssertEqual(envelope.frame(at: 0.18, microphoneEnabled: true).level, peak, accuracy: 0.000001)
        XCTAssertEqual(envelope.frame(at: 0.36, microphoneEnabled: true).level,
                       peak * exp(-1), accuracy: 0.000001)
        XCTAssertEqual(envelope.frame(at: 5, microphoneEnabled: true).level, 0)
    }

    func testMuteImmediatelyClearsEnvelopeAndOldAudioCannotReturnAfterReenable() {
        var envelope = VoiceActivityEnvelope()
        envelope.ingest(rms: 1, at: 1)
        XCTAssertGreaterThan(envelope.frame(at: 1.1, microphoneEnabled: true).level, 0)
        let muted = envelope.frame(at: 1.1, microphoneEnabled: false)
        XCTAssertEqual(muted.level, 0)
        XCTAssertFalse(muted.isVisible)
        let reenabled = envelope.frame(at: 1.2, microphoneEnabled: true)
        XCTAssertEqual(reenabled.level, 0)
        XCTAssertTrue(reenabled.isVisible)
        envelope.ingest(rms: 1, at: 1.2)
        XCTAssertGreaterThan(envelope.frame(at: 1.24, microphoneEnabled: true).level, 0)
        envelope.reset()
        XCTAssertEqual(envelope.frame(at: 1.3, microphoneEnabled: true).level, 0)
    }

    func testSmoothingIsIndependentOfRenderCadenceIncludingStaleBoundary() {
        var oneStep = VoiceActivityEnvelope()
        var manySteps = VoiceActivityEnvelope()
        oneStep.ingest(rms: 1, at: 0)
        manySteps.ingest(rms: 1, at: 0)
        for index in 1...30 { _ = manySteps.frame(at: Double(index) / 100, microphoneEnabled: true) }
        XCTAssertEqual(oneStep.frame(at: 0.3, microphoneEnabled: true).level,
                       manySteps.frame(at: 0.3, microphoneEnabled: true).level, accuracy: 0.000001)
    }

    func testAudioUpdatesBetweenFramesPreserveCadenceAndAcceptDelayedPackets() {
        var sparse = VoiceActivityEnvelope()
        var frequent = VoiceActivityEnvelope()
        for value in [0.1, 0.3, 0.05] {
            let time = value == 0.1 ? 0.0 : (value == 0.3 ? 0.05 : 0.1)
            sparse.ingest(rms: value, at: time)
            frequent.ingest(rms: value, at: time)
            _ = frequent.frame(at: time + 0.02, microphoneEnabled: true)
        }
        XCTAssertEqual(sparse.frame(at: 0.14, microphoneEnabled: true).level,
                       frequent.frame(at: 0.14, microphoneEnabled: true).level, accuracy: 0.000001)

        var delayed = VoiceActivityEnvelope()
        _ = delayed.frame(at: 10, microphoneEnabled: true)
        delayed.ingest(rms: 1, at: 9.99)
        XCTAssertGreaterThan(delayed.frame(at: 10.04, microphoneEnabled: true).level, 0)
    }

    func testContinuousDelayedMicrophonePacketsStillAttackBetweenVideoFrames() {
        for delay in [0.2, 0.35, 0.5] {
            for frameRate in [30.0, 60.0] {
                var envelope = VoiceActivityEnvelope()
                _ = envelope.frame(at: 10, microphoneEnabled: true)
                var nextPacketTime = 10.0
                for frameIndex in 0...Int(frameRate) {
                    let renderTime = 10 + Double(frameIndex) / frameRate
                    // Live microphone PCM arrives every 20 ms, with an older capture PTS.
                    while nextPacketTime <= renderTime {
                        envelope.ingest(rms: pow(10, -30.0 / 20), at: nextPacketTime - delay)
                        nextPacketTime += 0.02
                    }
                    let frame = envelope.frame(at: renderTime, microphoneEnabled: true)
                    if frameIndex > 0 {
                        XCTAssertGreaterThan(frame.level, 0,
                            "Ordered PCM delayed by \(delay)s must not be stale on arrival")
                    }
                    if renderTime >= 10.2 {
                        XCTAssertGreaterThan(frame.level, 0.49)
                    }
                }
            }
        }
    }

    func testDelayedMicrophoneFreshnessExpiresFromVisualTimeButOrderingUsesCaptureTime() {
        var envelope = VoiceActivityEnvelope()
        _ = envelope.frame(at: 10, microphoneEnabled: true)
        envelope.ingest(rms: 1, at: 9.5)
        let attack = envelope.frame(at: 10.04, microphoneEnabled: true).level
        XCTAssertEqual(attack, 1 - exp(-1), accuracy: 0.000001)

        // A newer captured packet must be accepted even though both PTS values trail video.
        envelope.ingest(rms: 0, at: 9.52)
        // A reordered packet must not restore speech or refresh freshness.
        envelope.ingest(rms: 1, at: 9.51)
        XCTAssertEqual(envelope.frame(at: 10.22, microphoneEnabled: true).level,
                       attack * exp(-1), accuracy: 0.000001)

        var disconnected = VoiceActivityEnvelope()
        _ = disconnected.frame(at: 10, microphoneEnabled: true)
        disconnected.ingest(rms: 1, at: 9.5)
        let peak = 1 - exp(-0.18 / 0.04)
        XCTAssertEqual(disconnected.frame(at: 10.18, microphoneEnabled: true).level,
                       peak, accuracy: 0.000001)
        XCTAssertEqual(disconnected.frame(at: 10.36, microphoneEnabled: true).level,
                       peak * exp(-1), accuracy: 0.000001)
        XCTAssertEqual(disconnected.frame(at: 15, microphoneEnabled: true).level, 0)
    }

    func testInvalidLevelsAndTimestampsNeverPoisonTheEnvelope() {
        for value in [Double.nan, .infinity, -.infinity, -1] {
            var envelope = VoiceActivityEnvelope()
            envelope.ingest(rms: value, at: 0)
            XCTAssertEqual(envelope.frame(at: 0.1, microphoneEnabled: true).level, 0)
            envelope.ingest(rms: 1, at: value)
            XCTAssertEqual(envelope.frame(at: 0.12, microphoneEnabled: true).level, 0)
            XCTAssertEqual(envelope.frame(at: value, microphoneEnabled: true), .quiet)
        }
    }

    func testOutOfOrderPacketsCannotReplaceTheLatestMicrophoneReading() {
        var envelope = VoiceActivityEnvelope()
        envelope.ingest(rms: 1, at: 2)
        envelope.ingest(rms: 0, at: 1)
        XCTAssertEqual(envelope.frame(at: 2.04, microphoneEnabled: true).level,
                       1 - exp(-1), accuracy: 0.000001)
    }
}
