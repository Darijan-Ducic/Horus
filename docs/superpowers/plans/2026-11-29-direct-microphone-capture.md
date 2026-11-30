# Direct Microphone Capture Implementation Plan

**Goal:** Fix confirmed silent headphone recordings before publishing Horus to main.

**Evidence:** In the final no-probe installed1.13.3 release, the user spoke with Camera/Microphone On and Mac Audio Off. Saved5B2D contains exact digital-zero AAC and the ring stays still. The system selects authorized, unmuted AirPods Max in both Core Audio and AVFoundation. An earlier comparison run delivered healthy direct AVFoundation PCM while ScreenCaptureKit-only microphone capture has now failed again.

**Architecture:** Give AVFoundation exclusive microphone ownership. ScreenCaptureKit continues recording the display and Mac Audio, with microphone capture disabled and no microphone output registered. Forward canonical48kHz mono Float32 microphone samples, with original host-clock PTS, through the existing writer queue, gain/gate and voice-envelope path. The camera/countdown still waits for capture preparation before its synchronous commit.

## Steps

- [x] Add generation-safe MicrophoneService with injected hardware-free lifecycle tests, fixed output format, no monitoring/playback and runtime-failure reporting. Construction/idle/MicOff does not open hardware.
- [x] In RecordingEngine.prepare, construct and own one microphone service for the run; start only when enabled, and stop it on every failed/cancelled prepare and normal Stop before finishing the writer.
- [x] Route direct PCM through MovieRecorder.acceptMicrophoneFrame; synthetic microphone fixtures use the same adapter. Reject stale queued microphone generations across Off→On. Convert original capture timing from session to host clock without using arrival time, and preserve existing mixing/export behavior.
- [x] Live MicOn starts behind a closed writer gate, then commits only for the same active run. MicOff closes the writer gate immediately and stops the service. Skip SCKit configuration changes for microphone-only transitions; failure stops a newly started service and preserves the previous route/gates.
- [x] Verify permission failure, cancellation during start, Stop during enable, queued PCM and native/saved ring/audio source isolation with focused and full tests; independent review found no remaining material lifecycle findings.
- [x] Build/sign/install1.13.4(34), verify real headphone audio without diagnostic sessions, decoded AAC and encoded ring movement, repeated aligned starts and normal Stop. Off/On source boundaries are covered by decoded automated and lifecycle tests; the user confirmed live ring response.
- [ ] Document the final flow matrix and remaining hardware-only limits, commit verified changes, push all authentic history to the user-approved private Darijan-Ducic/Horus main, and verify remote HEAD.
