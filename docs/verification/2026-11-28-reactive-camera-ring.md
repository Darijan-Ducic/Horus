# Voice-reactive ring — Horus 1.11.0 (23)

Verified November 28, 2026.

## Visual direction

The user requested an audio-reactive border inspired by a radial spiked portrait and confirmed **microphone/voice only**. After the first preview, they requested larger, fuller black spikes. The final shared geometry has **40 broad black teeth**, a connected base and a white contrast halo. Silence leaves a thin border. PNG/GIF previews use the same geometry as the app and are labeled prototypes with a placeholder camera.

The existing 220-point face, normalized placement and 24-point screen inset are unchanged. Only the transparent floating panel expands around it, up to 22 points per side. Clamp/drag callbacks convert panel bounds back to face bounds. Native canvas ring updates replace only a shape path, preserving the previous horizontal-drag fix and fixed Studio geometry.

## Audio and rendering

PCMLevelMeter reads gain-adjusted microphone samples only after successful audio append. It supports existing PCM formats without changing sample storage or opening a new capture session. Mac Audio does not feed the effect. VoiceActivityEnvelope uses host time, quick attack, slower release, a silence floor and stale-callback expiry. Mute/gain-zero gates the effect; Camera Off or a missing frame suppresses camera and ring together.

Only the writer advances the envelope. A small locked box carries its immutable level/time frame to native previews, which poll at up to 30 Hz without broad SwiftUI redraws. The saved compositor rasterizes only the camera-sized ring into a reused bitmap context; quiet artwork is cached. The microphone is not monitored before recording and there is no loopback, playback, additional audio engine or external service.

Stop clears the native effect after the final live render. Final-frame draining preserves saved-video timing without republishing a frozen speaking crown during saving. All native polling stops for detached/hidden/occluded previews; floating previews detach their session when hidden.

## Verification

The final complete `swift test` run passed **148 tests, 0 failures**, in **51.470 seconds**. New checks cover PCM formats/immutability/nonfinite data, deterministic attack/release/stale/mute behavior, bounded ring geometry, native layer/drag/lifecycle behavior and decoded MP4 pixels.

The three saved-video tests verify a visibly larger black crown while synthetic microphone samples arrive, immediate neutral frames with Microphone Off, no reaction to loud Mac Audio while the microphone gate is enabled but silent, and no camera/ring with Camera Off even when a camera frame is retained. Test phase images are prepared before recording so CPU generation cannot falsely label muted frames as speaking frames. A zero/infinite geometry sentinel was also corrected during validation.

Retina synthetic measurements at 2940 × 1912:

| Pipeline | Decoded FPS | Maximum PTS gap |
| --- | ---: | ---: |
| Camera, active microphone and reactive ring | 60.20 | 0.0183 s |
| Screen only | 60.35 | 0.0183 s |

These local measurements do not guarantee a minimum FPS on other workloads. All media in automated tests was generated locally; no test played tones or opened camera/microphone hardware. Existing source-switch, MP4 mixing, countdown, window and horizontal-drag tests also passed. Independent integration review found no remaining actionable defects after the stop-state correction.

## Release and installation

Release build completed in **10.69 seconds**. Built and installed bundles passed deep, strict signature verification with the existing Apple Development identity and unchanged designated requirement. No privacy approvals were reset. The previous app was observed idle, quit normally and replaced through the exact-manifest installer. The old bundle was moved recoverably to Trash; the build copy was moved to `/Applications/Horus.app` rather than duplicated.

Installed version **1.11.0 (23)** was reopened and inspected Ready. **Camera Off / Microphone On / Mac Audio On** were restored. There were no error/permission dialogs. Spotlight returned only the active installed path. No new private recording or live spoken-voice acceptance test was performed for this release; saved effect behavior is established by the synthetic MP4 pixel checks.

## Evidence

- Full suite: `/tmp/horus-1.11.0-final-tests.log`
- Build: `/tmp/horus-1.11.0-build.log`
- Bold PNG: `/Users/darijan/.codex/visualizations/2026/11/23/01a20a23-1e66-7633-afc7-4d506ef249a6/horus-reactive-ring-preview-bold.png`
- Bold GIF: `/Users/darijan/.codex/visualizations/2026/11/23/01a20a23-1e66-7633-afc7-4d506ef249a6/horus-reactive-ring-preview-bold.gif`

All work stayed local, including documentation lookups. No TinyFish or other network integration was used or added. The repository has no Git remote; verified changes are recorded in local commits.
