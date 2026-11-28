# Source switches and visible start implementation plan

**Goal:** Verify all three source switches in final MP4s and show 1 → 2 → 3 → START before capture.

**Architecture:** RecordingCountdown owns typed phases and timing. CountdownOverlay renders each phase; AppModel keeps the gate before engine.start. Existing writer gates are tested together without unrelated refactoring.

**Tech stack:** SwiftUI/AppKit, ScreenCaptureKit, AVFoundation, XCTest and local ffmpeg.

## Tasks

- [x] Implement Phase (.one, .two, .three, .start) with texts 1/2/3/START and 1/1/1/0.5-second durations in RecordingCountdown.swift. Update CountdownOverlay.swift to render text and accessibility labels. Update only countdown-related lines in AppModel.swift and OverlayController.swift.
- [x] Rewrite RecordingCountdownTests.swift expectations for monotonic minimum display durations and the final START interval. Cover cancellation at all phases, cancellation before presentation, rendering delays, late wake-ups and wait failures. Run integrated tests after stable agent handoffs.
- [x] Create SourceSwitchMatrixTests.swift covering all eight camera/microphone/system-audio combinations. Encode synthetic screen/camera frames and distinct 500/1000 Hz PCM even while disabled. Wait for encoded frames, then decode H.264 pixels and AAC spectra to verify enabled and disabled sources.
- [x] Run swift test once after integration and resolve failures. Build Horus 1.8.0 (19) with the existing stable signing identity; verify its signature. Gracefully quit the idle installed app and move the bundle into Applications with the existing single-copy installer.
- [x] Check Record/Cancel and switch values in the native app. Inspect an actual recording with microphone-only, system-only, combined and muted phases. The calibration tone was stopped at the user’s request; the saved test uses human voice and existing/user-chosen system audio. Preserve user settings. Stop the test tone, leave the user-participated MP4 in Downloads for review and remove private crops.
- [x] Update verification evidence and README. Make meaningful verified local commits; no Git remote is configured.
