# Retina and 60 FPS implementation plan

**Goal:** Record sharper Retina MP4s at a target of 60 FPS with graceful frame dropping under load.

**Architecture:** VideoRecordingQuality owns resolution and encoder cadence/bitrate policy. RecordingEngine configures ScreenCaptureKit and MovieRecorder from that policy. MixedAudioExporter combines audio separately and remuxes compressed video unchanged.

**Tech stack:** Swift, ScreenCaptureKit, Core Image, AVFoundation, XCTest.

- [ ] Add VideoRecordingQuality.swift and policy tests for Retina scale, native/non-Retina, portrait/large sources, invalid input, even sizing and bounded bitrate. API: targetFPS, frameDuration, resolution(points:pixelScale:fallbackPixelSize:), bitrate(width:height:).
- [ ] Wire RecordingEngine to contentRect × pointPixelScale with display-mode pixel fallback, 1/60 capture/compositor timing, encoder FPS 60 and two-second keyframes. Set AppModel's display pixel-size metadata from the same real display mode. Preserve locking behavior.
- [ ] Keep real host-clock PTS and readiness skips. Add a native-size/no-overlay buffer fast path and preserve requested stop time. Add saved-media tests that simulate video pressure without using hardware or playing audio.
- [ ] Add MixedAudioExporter and tests that compare compressed H.264 payloads/timing before and after combining two audio tracks, verify a single mixed AAC track and clean intermediate files. Delegate only owned new files; root integrates the call while retaining source recovery.
- [ ] Run focused tests and a full swift test after stable handoffs. Measure real synthetic Retina throughput and request an independent review. Fix any failures before release.
- [ ] Bump 1.10.0 (22), build with the stable Apple Development identity, inspect installed app idle/source settings, quit normally and perform exact-manifest single-copy replacement. Verify signature/version/native Ready and restore settings. No recording is needed merely to inspect the UI.
- [ ] Update README and verification evidence, commit logical verified changes locally and close the work plan. No Git remote is configured; do not invent a push or deployment.
