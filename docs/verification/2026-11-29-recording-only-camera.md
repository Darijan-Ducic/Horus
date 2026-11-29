# Recording-only camera — Horus 1.12.1 (27)

Studio uses an editable placement circle instead of a live webcam feed. Camera On at rest is a recording preference: opening Studio, toggling On, moving and resizing do not request camera permission or start/configure capture hardware. Studio also remains a placeholder if opened during a recording. The floating recording camera and saved video retain their live feed, mirroring, Clean Signal effect and border resizing.

Record prepares permissions without camera capture, runs the full 1 → 2 → 3 → START sequence, hides it, then starts the camera and recording. Cancellation and generation checks prevent delayed permission/enable completions from opening an idle camera. Stop, failed startup, unexpected capture termination and shutdown release it; returning to Studio cannot restart it. Camera On preference is preserved after Stop.

The writer queue now retains the stop-time camera pixel buffer before invoking the hardware-release callback. Final-frame draining uses that image while stream shutdown/export complete, and still honors Camera Off. The camera-running observer leaves the writer gate unchanged during intentional stopping, preserving the saved tail.

## Automated verification

Final full `swift test`: **207 tests, 0 failures**, **80.296 seconds**. Coverage includes idle On/Off/On with empty session inputs/outputs and unchanged permissions; move/resize without hardware; cancelled authorization; permission/countdown/start ordering; stale enable rejection; placeholder session detachment; and stop preference/frame cleanup.

Decoded H.264 tests force a blocked stop-time render and three final-drain retries, clear the live camera frame, and verify the saved final camera plus voice ring remain. A Camera Off variant removes both. Direct finish compatibility, source switches, MP4 timing/audio, camera resizing and existing UI checks pass. Tests use synthetic media and play no audio.

Synthetic Retina 2940 × 1912 recording: camera/ring **60.30 fps**, max PTS gap **0.0200 seconds**; screen-only **60.40 fps**, max gap **0.0183 seconds**. Release build passed in **19.43 seconds**. Independent review found no blocking issues; the inactive Enable camera accessibility action was removed from positioning mode and tested.

The initial full run had one exact CGFloat equality assertion (120.00000000000001 versus 120); it was corrected to a 1e-6 tolerance. The final run above passed all checks.

## Installed native acceptance

Installed **1.12.1 (27)** retains the stable designated requirement, exactly matches the built bundle manifest, and passes strict signature verification. The build copy was moved into `/Applications/Horus.app`; the previous bundle was recoverably trashed. Spotlight returned only the installed app.

The reopened app showed Camera On, Ready and Record enabled with a pencil camera-position placeholder, with no live webcam image. Actual border dragging enlarged the placeholder and an inner drag moved it. The 220-point preference and lower-right position were restored, then the pre-update Camera Off / Microphone On / Mac Audio On settings were restored. No permission/error dialogs appeared. No private desktop recording or live hardware startup test was performed for this release; startup ordering and final-video behavior are verified by the device-free and decoded MP4 checks.

Logs: `/tmp/horus-1.12.1-tests.log`, `/tmp/horus-1.12.1-build.log`, `/tmp/horus-1.12.1-installed.json`. Initial precision-only failure: `/tmp/horus-1.12.1-tests-initial.log`.
