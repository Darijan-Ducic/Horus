# Voice-reactive ring implementation plan

**Goal:** Animate a bolder black ring around the webcam from microphone audio and preserve it in the final MP4.

**Architecture:** PCMLevelMeter feeds a writer-owned VoiceActivityEnvelope; CameraEffectState publishes immutable render frames. Shared AudioReactiveRingGeometry drives native shape layers and CameraRingRenderer's small bitmap for Core Image. Existing face placement stays unchanged.

- [x] Confirm microphone-only response and show Quiet/Speaking previews. Apply user steering for larger, fuller black spikes: 40 broad teeth, calm border and white contrast halo.
- [x] Add read-only PCM measurement, sanitized effect-frame transport and deterministic attack/release/stale/mute model with tests.
- [x] Add shared bounded geometry, inverse face/panel conversions and vector preview artifacts; integrate persistent native ring layers without full-canvas redraws.
- [x] Wire RecordingEngine microphone-only measurement, immutable frame publication, camera gating and reset paths. Composite a reusable camera-sized ring image into saved video. Default opt-out preserves standalone legacy tests; production explicitly passes the effect state.
- [x] Verify synthetic saved-video voice/Mic Off/Mac Audio/Camera Off behavior, native dragging/clamping/lifecycle, Retina performance and the full regression suite. Request independent code review and fix findings.
- [x] Build/sign/install 1.11.0 (23) with the stable identity and single active copy; inspect only an idle installed app and restore source settings. Keep all checks local and never play test tones.
- [x] Document final evidence and commit verified changes locally. No Git remote is configured.

Evidence: [148 passing tests, recorded-pixel checks and installed release](../../verification/2026-11-28-reactive-camera-ring.md).
