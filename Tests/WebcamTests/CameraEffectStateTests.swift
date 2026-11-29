import Foundation
import XCTest
@testable import Horus

final class CameraEffectStateTests: XCTestCase {
    func testSnapshotIsStableAndResetClearsPublishedFrame() {
        let state = CameraEffectState()
        XCTAssertEqual(state.snapshot(), .quiet)
        let frame = CameraEffectFrame(level: 0.6, hostTime: 123)
        state.publish(frame)
        for _ in 0..<10 { XCTAssertEqual(state.snapshot(), frame) }
        state.reset()
        XCTAssertEqual(state.snapshot(), .quiet)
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
        XCTAssertEqual(envelope.frame(at: 1.1, microphoneEnabled: false).level, 0)
        XCTAssertEqual(envelope.frame(at: 1.2, microphoneEnabled: true).level, 0)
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
