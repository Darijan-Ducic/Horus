# Floating Camera Desktop Visibility Implementation Plan

**Goal:** Keep the recording camera visible when another app is active, while retaining its existing saved-video behavior.

**Architecture:** Use the existing shared native panel factory and add the AppKit role for joining other applications' window sets. Expose that factory internally for device-free tests without changing the camera, recording engine or layout.

**Tech Stack:** Swift, AppKit, XCTest.

## Tasks

- [x] Trace native presentation using geometry-only diagnostics and compare the inactive app with an active app. Eliminate persistent zero-size geometry and later hide callbacks.
- [x] Confirm the one-variable `.canJoinAllApplications` correction in a live recording, with Horus inactive, and verify the circular camera remains in the saved clip.
- [x] Replace the diagnostic geometry probe with actual `OverlayController.makePanel()` tests. Run `swift test --filter CameraOverlayPresentationTests` with the role removed and confirm its required-role assertion fails; restore the fix.
- [x] Run full `swift test`, review the final focused diff, and verify all temporary diagnostic code has been removed.
- [x] Build signed Horus 1.12.3 (29), replace the installed copy, and verify the final native desktop camera during recording and its disappearance on Stop. Restore all source preferences On.
- [x] Document verification and commit only the reviewed task files locally.

Verification: [tests, native acceptance and installation](../../verification/2026-11-29-floating-camera-desktop.md).
