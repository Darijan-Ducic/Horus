# Doubled Clean Signal — Horus 1.11.2 (25)

At maximum microphone level every Clean Signal stroke is twice its former length. The theoretical stroke limit increases from 16 to 32 points at a 220-point face. Quiet marks remain 0.42 points long, with the same 0.82-point width, 5.5-point gap, 80 fixed radial roots, timing and microphone-only envelope. Intermediate voice levels interpolate continuously from the unchanged quiet state.

Drawing padding increases from 22 to 39 points. CameraPlacementGeometry fits the complete outer panel with a one-point display margin and returns face coordinates. Studio placement, floating movement, anchors and saved-video normalization share this calculation. A regular display retains the 220-point face inside a 298-point transparent panel, leaving 40 points between the face and display edge. Tiny displays proportionally fit the complete artwork. The existing circular hit region and fixed Studio window remain unchanged.

## Verification

- Original/new source comparison: 320 full-voice strokes over four phases exactly doubled, with unchanged roots and quiet paths. Maximum numerical error: 1.1718571004216928e-13 points.
- Production-renderer normal/max comparison and individual PNGs rendered and visually inspected. Sources preserved in the visualization directory under `horus-clean-double-source-20261129`.
- Full `swift test`: **157 tests, 0 failures**, **52.522 seconds**. Includes exact doubling, quiet/interpolation, full-panel containment, negative monitor origins, tiny displays, anchor round trips and Studio/recording pixel alignment. Existing decoded H.264 checks for microphone response, mute, Mac Audio isolation and Camera Off passed.
- Synthetic Retina camera/ring recording at 2940 × 1912: **60.25 fps**, maximum PTS gap **0.0183 seconds**. Screen-only: **60.15 fps**, same maximum gap.
- Independent read-only source and test review found no actionable issues.
- Release build passed in **9.20 seconds**. Installed bundle passed strict signature verification, retained its designated requirement and exactly matched the built file manifest. Build copy moved to `/Applications/Horus.app`; replaced copy recoverably trashed. Spotlight returned only the installed app.
- Reopened installed version **1.11.2 (25)** and inspected Ready with Record enabled. Restored **Camera Off / Microphone On / Mac Audio On** from the pre-update state. No permission/error dialogs appeared. No playback, new desktop recording or live spoken-voice acceptance test was performed.

Logs: `/tmp/horus-1.11.2-tests.log`, `/tmp/horus-1.11.2-build.log`, `/tmp/horus-1.11.2-installed.json`. Comparison: `/Users/darijan/.codex/visualizations/2026/11/23/01a20a23-1e66-7633-afc7-4d506ef249a6/horus-clean-double-normal-and-maximum-20261129.png`.
