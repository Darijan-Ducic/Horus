# Hide Studio Before Countdown Implementation Plan

**Goal:** Record hides the existing Studio window before permission/countdown work and capture.

**Architecture:** Keep synchronous window visibility at the AppModel call site. StudioWindowPolicy provides a shared lookup and hiding operation; the existing asynchronous startup gate and recovery paths retain their responsibilities.

**Tech Stack:** Swift, AppKit, SwiftUI, XCTest.

## Tasks

- [x] Add native-window tests in `StudioWindowPolicyTests.swift` and an actual AppModel immediate-cancel test in `RecordingStudioVisibilityTests.swift`. Assert hidden before the first await, unchanged window geometry/content, and restored visibility after cancellation without starting devices.
- [x] Run `swift test --filter RecordingStudioVisibilityTests` and confirm the original visibility regression before adding the hide operation.
- [x] Add `StudioWindowPolicy.studioWindow(in:)` matching identifier `studio` or title `Horus`, and `hideStudio(in:)` calling `orderOut(nil)`. Call hide immediately after `preparing = true` in `beginRecording`, before `startTask = Task`. Remove late `miniaturize`; use the shared lookup in `showStudio`.
- [x] Run the native visibility tests with `RecordingCameraStartupTests` and `RecordingCountdownTests`, then full `swift test`. Verify unchanged permission/countdown/camera ordering and cancellation recovery.
- [x] Review the focused diff, bump to 1.12.2 (28), run `./scripts/build-app.sh`, verify signer, quit the idle installed app and replace it using the established single-copy installer.
- [x] Verify installed Studio and a cancellable countdown without starting capture; restore all source preferences. Record exact evidence and commit only this task's reviewed files.

Verification evidence: [native acceptance, tests and installation](../../verification/2026-11-29-hide-before-countdown.md).
