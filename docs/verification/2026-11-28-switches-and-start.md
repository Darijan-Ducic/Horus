# Source switches and visible start — November 28, 2026

## Installed behavior

Horus **1.8.0 (19)** keeps Camera, Microphone and Mac Audio in that order. After display selection and required permission preparation, Record shows **1 → 2 → 3 → START** on the chosen display. Each numeral is visible for at least one second and START for half a second. A delayed wake extends the sequence rather than skipping a phase. The overlay is hidden before ScreenCaptureKit and the movie writer start. Cancel during any phase keeps the recording gate closed.

## Automated evidence

The final full `swift test` run passed **90 tests, zero failures**, in 28.805 seconds. This includes deterministic nominal/late-wake/render-delay/cancellation/failure checks for the start sequence, and one integration test covering all **eight Camera × Microphone × Mac Audio combinations** through real H.264/AAC encoding and decoding. Both synthetic PCM routes continue delivering while disabled; a synthetic camera frame remains available while Camera is Off. Decoded pixels and distinct 500/1000 Hz spectra confirm only selected sources survive. These tests open no devices or private screens.

A fresh review caught an intermediate deadline implementation that could compress phases after a long stall. Each phase now schedules its minimum hold from the later of the previous deadline and its actual presentation time. The final tests cover that failure. Release build completed in 16.02 seconds. Strict stable-identity signing, matching designated requirement and exact installed file manifest passed. The build bundle was moved into Applications; the replaced app was moved to Trash.

## Actual installed-app evidence

With all sources Off, Record opened the two-display chooser. Selecting Built-in Retina Display showed Get ready… 1; Cancel returned to Ready and created no final or partial MP4. A subsequent actual recording progressed through the start gate to an advancing timer and saved normally after Stop. The user confirmed that it works.

The local acceptance MP4 is **217.600 seconds**, H.264 at **1470 × 956**, with one **48 kHz stereo AAC** track. All **6,514 frames** decode cleanly; frame presentation and packet decode timestamps strictly increase. Two approximately 130 ms startup gaps were observed, with no later gaps above 100 ms. This establishes readable video, not perfect constant frame cadence.

The user pronounced the requested test phrase during the microphone-only interval and confirmed completion. The audio was measured without playback or external transcription. Measurements below use stable intervals away from the observed UI transition boundaries.

| Interval | Observed enabled sources | Decoded native RMS, left/right | Result |
| --- | --- | --- | --- |
| 3–70 s | Microphone | 0.012502 / 0.012502 | Positive microphone-route audio; peak 0.431402 |
| 76–87 s | None | **0 / 0** | Exact silence in both channels |
| 92–140 s | Mac Audio | 0.008511 / 0.008447 | Positive system-route audio with microphone Off |
| 146–162 s | Camera + Mac Audio | 0.008173 / 0.008252 | Camera and system audio continue together |
| 168–185 s | All three | 0.008453 / 0.008453 | Capture continues with all switches On |
| 193–202 s | Camera | **0 / 0** | Camera video continues with both audio sources muted |
| 208–214 s | None | **0 / 0** | Screen-only video and exact silence |

No decoded sample clips in either native channel. Declared audio ends 35 ms before the 217.600-second video; decoded audio reaches the final video frame, with no multi-second truncation. All-on energy alone does not isolate the microphone contribution from system audio; independent microphone-only and system-only intervals establish those routes separately. The phrase was not transcribed or assessed for exact intelligibility.

Private video inspection confirms no camera at 10 seconds, a circular live camera image at 150 and 198 seconds, and screen only at 210 seconds and the final frame. The camera showed the room during inspection. The first frame has no large countdown or START overlay. A small reduced-scale Horus view is visible over Codex in the first frame. It appears to be the computer-use preview; this test does not establish a failure of Horus's own-window exclusion from that preview alone.

## Headphone input

At the post-test device inspection, macOS reported **AirPods Max** as the default audio input and output. Horus leaves `SCStreamConfiguration.microphoneCaptureDeviceID` unspecified, which the installed Apple SDK documents as using the system default microphone. Thus the current Microphone source is the headphones; Mac Audio is the separate system-sound route. The microphone device identity was not logged at the beginning of the acceptance clip. No global audio input/output setting was changed.

## Test sound and cleanup

The initial 660 Hz calibration tone was stopped immediately when the user requested it, and the user confirmed it stopped. No tone was playing during the saved acceptance recording. The subsequent Mac Audio check used existing/user-chosen system audio. No further test sound will be played without a new explicit request. Private crops and the temporary tone file are removed after inspection; the user-participated MP4 stays in Downloads for review. No audio was uploaded or played back by the analysis.
