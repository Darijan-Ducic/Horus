# Horus Worked interface and countdown implementation plan

**Goal:** Ship the selected square pencil UI and a large three-second countdown, then verify the native recorder end to end.

**Architecture:** Keep the existing SwiftUI studio, AppModel startup owner and ScreenCaptureKit engine. Isolate the shared material and countdown panel in focused UI files. A controllable countdown runner permits deterministic timing/cancellation tests without hardware.

**Stack:** SwiftUI, AppKit, AVFoundation, ScreenCaptureKit, Swift Package Manager.

- [x] Add `Sources/Webcam/UI/PencilStyle.swift` with deterministic pencil fill, square toggle style and common 2pt geometry. Update `StudioView.swift` to use them. No bitmap generation or font changes.
- [x] Add an AppKit countdown panel and a cancellable 3/2/1 runner; update `AppModel.swift` startup/stop cleanup. Request capture permissions before the countdown. Add focused synthetic tests verifying completion waits, cancellation and number order.
- [x] Apply the same fill and square geometry to floating recording controls in `OverlayController.swift`; no changes to live camera shape or movie composition.
- [x] Review the diff for state transitions, cancellation and accessibility. Run `swift test`, `./scripts/build-app.sh` and `codesign --verify --deep --strict build/Horus.app`; resolve concrete failures before continuing.
- [ ] Inspect the native studio and actual full-screen countdown; cancel once, then record a short sample with both audio routes, move the live camera and stop. Inspect saved MP4 video/audio, duration and camera composition. Record the exact limits of what hardware tests proved.
- [ ] Update the installed `/Applications/Horus.app` using a staged verified bundle while the existing app is idle. Capture updated UI screenshot, update README with evidence and commit reviewed task files. No remote is configured.
