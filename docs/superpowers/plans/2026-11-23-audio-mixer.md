# Audio Mixer Implementation Plan

> **For agentic workers:** Run capture/audio and native portrait tasks independently; integrate UI, inspect the result and review before committing.

**Goal:** Independent microphone/Mac gains in recorded MP4, with a screenshot of the draggable round webcam.

**Architecture:** Apply gain to copies of source PCM buffers on the existing serial writer queue. AppModel publishes gain bindings and forwards updates to RecordingEngine; native SwiftUI controls remain available during capture. Hardware-free demo uses vector portrait in the real floating panel.

**Tech Stack:** SwiftUI, AppKit, AVFoundation, CoreMedia, ScreenCaptureKit, XCTest, SwiftPM.

### Task 1: Audio engine

- [x] Add AudioGain buffer scaling preserving ASBD, layout, timestamps and original data; handle common float and signed PCM with saturation.
- [x] Add default gain arguments to engine/recorder and serial live updateAudioGains(microphone:system:).
- [x] Add tests for mute, gain ratio, source independence, live changes and encoded AAC amplitudes. Retain previous25 tests.

### Task 2: UI

- [x] Publish microphoneGain/systemGain (0...2), forward initial and live values, and show independent percentage sliders.
- [x] Lock source selection while busy, leave gains and webcam shape/size available during recording, disable during finalization.
- [x] Add mixer button to floating recording control to reopen studio without appearing in the recording.

### Task 3: Demonstration and delivery

- [x] Add DemoPortraitView and --demo startup; no camera or recording permitted in demo.
- [x] Capture screenshot of actual native studio with circle/mixer and demonstrate floating panel movement/size.
- [x] Run swift test, scripts/build-app.sh, signature/plist checks and independent review.
- [x] Close task-owned preview app; update README and save verified commits locally, no remote configured.
