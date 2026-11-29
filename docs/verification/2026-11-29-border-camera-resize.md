# Camera border resizing — Horus 1.12.0 (26)

Dragging the circular camera edge inward or outward changes its size without visible controls. Dragging slightly inside moves it. Diameter starts at 220 points and ranges from 120 to 360; the circle and Clean Signal border scale together. Studio and floating camera use the same model rectangle, including during recording. The Studio window remains fixed in size and movable.

The invisible edge band is five points on the floating face and three UI points in the Studio preview, capped relative to very small faces. Interaction mode is fixed on mouse-down. Resizing projects pointer movement along the initial radial direction and preserves the initial center unless fitting the complete artwork requires translation. Global native pointer coordinates and a fixed initial preview transform prevent drift as panel bounds change. Own model updates do not cancel an active resize; disable/hide/detach/display changes cancel it until mouse-up. System resize cursors provide feedback without handles. Studio accessibility increment/decrement actions use the same model path.

## Verification

The final complete `swift test` run passed **193 tests, 0 failures**, in **56.406 seconds**. New checks cover circular border/inner hit zones, radial and tangential movement, limit reversal, global/preview conversion, model echoes, lifecycle cancellation, diameter/model synchronization and tiny/negative-origin screens. Existing source switches, audio, countdown, window, ring and quality checks passed.

A decoded H.264 integration test changes the camera from 220 → 120 → 360 → 220 during one recording. It checks settled frames in each phase for center visibility, changing coverage and screen pixels outside the circular mask. No camera or microphone hardware is opened by automated tests. Native floating tests compare exact requested rectangles with 1e-6 tolerance; AppKit's integral panel frame is allowed its observed one-point quantization, while rendered face geometry must exactly follow that actual panel.

Independent review caught a center shift when proportionally fitting oversized artwork. Fitting now recenters the reduced outer rectangle before clamping translation; an asymmetric-display regression test checks both center coordinates. No review findings remain.

Synthetic 2940 × 1912 recordings measured **60.20 fps** with camera/ring and **60.40 fps** screen-only, both with maximum PTS gap **0.0183 seconds**. Release build passed in **10.06 seconds**.

## Installed native acceptance

Stable-signed **1.12.0 (26)** was installed with the same designated requirement and an exact built-file manifest match. The previous bundle was recoverably trashed, the build copy moved into `/Applications/Horus.app`, and strict signature verification passed. Spotlight returned only the installed path.

In the installed Studio, an actual border drag enlarged the live circle; an inner drag moved the enlarged circle without resizing it; an inward border drag reduced it. No handle appeared. Accessibility increments restored the initial 220-point preference; an inner drag restored the lower-right placement. Camera Off / Microphone On / Mac Audio On were restored from the pre-update state, with Ready and Record available. The Studio frame stayed unchanged. No new desktop recording or playback was performed during this inspection; saved-video behavior is established by decoded synthetic MP4 checks.

Logs: `/tmp/horus-1.12.0-tests.log`, `/tmp/horus-1.12.0-build.log`, `/tmp/horus-1.12.0-installed.json`. Earlier targeted validation: `/tmp/horus-1.12.0-targeted-tests.log`; final full-suite results supersede its initial compilation/precision failures.
