# Recording Flow Audit Implementation Plan

**Goal:** Remove the post-countdown startup gap, verify real voice response, and keep Studio geometry stable across recording transitions.

**Architecture:** Separate asynchronous capture preparation from synchronous recording commit. Preserve hidden preview sessions during preparation, require first-frame readiness, distinguish prepared abort from saved stop, and separate raw microphone ordering from visual freshness. Reserve saved-footer geometry.

**Tech Stack:** Swift concurrency, AppKit/SwiftUI, ScreenCaptureKit, AVFoundation, Core Graphics, XCTest.

## Voice

- [x] Reproduce 200–500ms delayed packet failures; introduce independent raw-order and effective-freshness timestamps and rerun tests.
- [x] Inspect actual headphone route and raw/appended audio using temporary metadata-only diagnostics. Obtain a real spoken test and confirm nonzero decoded AAC.
- [x] Remove the direct microphone comparison service and all trace hooks before release.
- [ ] Validate real speech again on the final build without the comparison capture.

## Startup

- [x] Split `RecordingEngine.prepare` and synchronous `beginRecording`. Prepare streams, writer and the first complete screen frame during countdown; warm the camera preview and await its first frame.
- [x] Add independent capture preparation to the countdown gate; wait for all preparation and the complete countdown, then commit without suspension.
- [x] Abort prepared captures using writer cancellation. Test no pre-commit encoding, no cancelled movie, first-screen wait resolution/cancellation and all preparation failure orders.
- [x] Measure native stage ordering; distinguish window ordering from first displayed pixel timing.

## Layout and delivery

- [x] Reproduce native preview resizing across saved URL insertion/removal, reserve a 20-point footer and keep header height fixed.
- [x] Run focused and full tests and obtain independent source review.
- [x] Build/install the final stable-signed app, verify the native Ready screen, restore all three source preferences and document exact evidence and limitations.
- [ ] Complete the final no-comparison spoken acceptance; user readiness is pending.
- [x] Commit verified implementation changes locally; no remote configured. Layout: `0ab437c`; voice-envelope timestamps: `b8e7f09`; prepared startup and version: `7164105`.
