# Camera Warmup and White Ring Implementation Plan

**Goal:** Prepare the camera during the countdown and show white microphone strokes only while Microphone is enabled.

**Architecture:** Extend the existing startup gate with concurrent camera preparation, retaining AppModel's cleanup. Transport explicit effect visibility from writer to native/export renderers, with synchronous mute gating. Keep the current overlay panel role and all geometry.

**Tech Stack:** Swift concurrency, AppKit, Core Graphics/Core Image, AVFoundation, XCTest.

## Camera startup

- [x] Replace obsolete after-countdown camera tests with controlled warmup/countdown gates; assert capture waits for both completion orders, and errors/cancellation cannot capture.
- [x] Add `prepareCamera` to `RecordingCameraStartup.run`; after permissions start it as a structured child concurrently with countdown, await both, hide countdown, then start screen capture. AppModel moves `camera.start()` out of the final capture closure and into camera preparation, retaining cancellation/display/readiness checks.

## Ring state and renderers

- [x] Add explicit `CameraEffectFrame.isVisible`, visible `.quiet`, and `.hidden`. Gate shared publication synchronously on source visibility so mute cannot be undone by an already computed frame.
- [x] Update writer source transitions and envelope, export white strokes, and return no ring when hidden. Test decoded white pixels and complete absence after Off, including resumed On.
- [x] Update native ring white stroke and full visibility comparisons; hide on disabled/occluded/dismantled states and restore from shared state. Add device-free native tests for quiet/loud/Off/On without changing the camera mask.

## Verification and delivery

- [x] Run focused startup/effect/native/export tests, inspect every failure, then full `swift test`. Obtain independent review across the implementation areas and confirm no audio playback/device activation by synthetic tests.
- [x] Build signed 1.13.0 (30), install one active Applications copy with the same signer, and check native warmup/cancel, desktop camera and Microphone Off/On white strokes.
- [x] Restore all source preferences, document evidence and create a local commit for reviewed work.

Verification: [startup, decoded white ring, native acceptance and installation](../../verification/2026-11-29-camera-warmup-white-ring.md).
