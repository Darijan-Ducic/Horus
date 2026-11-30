# Stronger white voice ring — Horus 1.13.3 (33)

The shared Clean Signal geometry now gives ordinary microphone levels a stronger visual response. At the 220-point face, quiet line length increases from0.42 to0.8points; speaking lengths change from6–32 to8–38points. The visual response exponent changes0.7→0.55. At a representative normalized level0.35, excursion rises47.96%→56.14%; the mean line length at time2.1 grows8.196→11.730points (+43.1%). These are controlled geometry comparisons, not a live microphone loudness measurement.

The white color,80 open rounded strokes,0.82-point reference width,5.5-point face gap, stable roots and still silence remain. Microphone Off hides the ring; Camera Off removes face and ring; system audio does not drive the effect. Audio gain, microphone routing, timing envelope and startup code were not changed. Face minimum150, maximum360 and default220 remain.

Padding increases39→45points, so the reference panel grows298→310 while the face keeps its diameter. Maximum painted reach43.91points is inside the45-point allocation with1.09points of safety. Native preview, floating camera and saved-video renderer consume that same geometry. At a display corner the reference face moves inward6points; constrained displays still proportionally fit the complete artwork.

## Verification

- New normal-level behavior case was run first against the old production code:80 per-spoke assertions failed at47.96% excursion versus the>55% requirement. Log `/tmp/horus-1.13.3-voice-response-red.log`.
- Existing geometry, native-layer, placement, resizing and encoded-white-ring fixtures were updated. Export measurements cover the enlarged ring with the same colors, thresholds and Mic Off/Camera Off assertions.
- First full suite exposed4 stale exact canvas-coordinate assertions caused by the larger reserved ring. Updated expected geometry without relaxing tolerance; all21 canvas tests passed. Logs `/tmp/horus-1.13.3-tests.log` and `/tmp/horus-1.13.3-canvas-tests.log`.
- Final full suite: **233 tests,0 failures**,59.217seconds. Includes decoded H.264 ring behavior, quiet/mute/reenable, Mac Audio isolation and frame-bound checks. Log `/tmp/horus-1.13.3-tests-final.log`.
- Synthetic Retina overlay60.10fps and screen-only60.05fps; maximum PTS gap0.0183seconds in both workloads.
- Independent production review found no actionable bounds/rendering defect. No playback, test tones through speakers or hardware capture were used.
- Stable-signed release build passed; Swift production compilation8.06seconds. Log `/tmp/horus-1.13.3-build.log`.
- Installed `/Applications/Horus.app` is **1.13.3 (33)**. Exact file manifest, same designated signer and strict signature validation passed. Receipt `/tmp/horus-1.13.3-installed.json`; replaced copy is recoverable in Trash. Native app reopens Ready with Camera/Microphone/Mac Audio On and its placeholder camera.

The earlier recording-flow audit's final no-comparison spoken acceptance remains a separate pending check. No new real-voice recording was started for this visual tuning.
