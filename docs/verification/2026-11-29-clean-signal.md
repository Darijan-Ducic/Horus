# Clean Signal — Horus 1.11.1 (24)

The user selected Clean from three Signal line treatments. This update replaces the filled crown with 80 open, straight black strokes with rounded caps, 0.82 points wide at a 220-point face. The marks start 5.5 points outside the face, remain 0.42 points long in silence, and lengthen with the existing microphone envelope. Native previews and the saved MP4 use the same geometry and effect state.

The existing face size, 22-point transparent panel padding, anchor, drag/clamp behavior, audio routing and animator lifecycle are unchanged. No settings, audio sessions, monitoring or external services were added.

## Artwork and review

The production vector path was compared with the selected proposal across 16 level/time combinations. The maximum vertex difference was 3.0642768187916667e-12 points. A PNG rendered through the production CameraRingRenderer at Retina scale was visually inspected in quiet and speaking states. An independent read-only review found no actionable source or test issues.

## Automated verification

The complete `swift test` run passed **148 tests, 0 failures**, in **53.438 seconds**. Existing tests were adapted to the approved artwork. Coverage includes 80 open segments, stationary silence, bounded rounded caps, native no-fill/black-stroke styling and unchanged face/drag/lifecycle behavior.

Decoded H.264 frames verify voice-driven line growth, return to quiet after Microphone Off, no reaction to Mac Audio with an enabled but silent microphone, and complete removal with Camera Off even when a camera frame is retained. Integrated darkness outside the quiet stroke tips measures thin antialiased strokes after encoding. These checks use synthetic PCM and frames; no audio was played and no new live spoken-voice acceptance test was performed.

Retina integration results at 2940 × 1912:

| Scenario | Decoded fps | Maximum PTS gap |
| --- | ---: | ---: |
| Camera, microphone and Clean Signal | 60.15 | 0.0183 s |
| Screen only | 60.00 | 0.0183 s |

## Build and installed app

The release build completed successfully in 9.81 seconds. The installed bundle passed strict signature verification and retained the same Apple Development designated requirement. Its file manifest matched the built bundle exactly. The build copy was moved into `/Applications/Horus.app`; the replaced bundle was moved recoverably to Trash. Spotlight returned only `/Applications/Horus.app` as the active indexed copy.

The installed app was reopened and inspected Ready. Its quiet camera preview was inspected; Camera Off / Microphone On / Mac Audio On were then restored to match the pre-update state. No error or permission dialogs appeared.

Evidence logs: `/tmp/horus-1.11.1-tests.log`, `/tmp/horus-1.11.1-build.log`, `/tmp/horus-1.11.1-installed.json`. Production-renderer visual: `/Users/darijan/.codex/visualizations/2026/11/23/01a20a23-1e66-7633-afc7-4d506ef249a6/horus-clean-signal-production-20261129.png`.
