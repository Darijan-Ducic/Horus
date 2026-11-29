# Camera warmup and white microphone ring — Horus 1.13.0 (30)

## Startup

After permissions, camera preparation runs as a structured child concurrently with the complete 1 → 2 → 3 → START sequence. The callback is explicitly MainActor-isolated. Capture waits for both; slow readiness retains START. Cancellation drains the child, while AppModel Stop invalidates camera generations before waiting. The camera stays hidden until actual recording, and Camera On at rest still opens no hardware.

Nine controlled startup tests cover both completion orders, permission failure, early cancellation, cancellation during warmup/countdown, camera/countdown failures, structured draining and exactly-once countdown cleanup. Existing Studio visibility and idle camera tests pass.

## Ring visibility and color

The shared frame distinguishes visible silence from hidden Microphone Off. A synchronized publication gate rejects stale visible frames after mute. Native and exported strokes are white; hidden export frames produce no ring image. Native polling remains active in a visible recording window while muted so On can restore quiet strokes, then voice movement. Stop, failure and Camera Off hide the native effect without losing the saved final camera/ring frame.

Decoded synthetic H.264 tests verify visible white quiet tips, speech extension, complete ring absence after Off, quiet restoration on On, Mac Audio isolation and preserved final frames. A dark neutral fixture supplies contrast for subpixel white strokes; the production geometry and test density thresholds are unchanged. No test audio is played and synthetic tests do not start camera hardware.

## Automated verification

- Full `swift test`: **222 tests, 0 failures**, **100.545 seconds**.
- Focused decoded export rerun: **6 tests, 0 failures**, **17.638 seconds**.
- Independent cross-reviews of startup, native and backend changes found no blocking issues. `git diff --check` passes.
- Quality smoke tests also passed. Cadence varied under the active development workload: full-suite Retina overlay **31.53 fps**, screen only **60.15 fps**; focused rerun overlay **8.54 fps**, screen only **40.77 fps**. These measurements do not establish a fixed 60 fps rate. The target, resolution and quality settings are unchanged; WindowServer, Chrome and concurrent test workers showed substantial activity during the checks.

Logs: `/tmp/horus-1.13.0-focused.log`, `/tmp/horus-1.13.0-export.log`, `/tmp/horus-1.13.0-tests.log`, `/tmp/horus-1.13.0-quality.log`.

## Installation and native acceptance

Signed release build passed in **65.51 seconds**. `/Applications/Horus.app` is **1.13.0 (30)**, passes strict signature verification, has the same designated signer, and matches the exact build manifest. The build copy was moved into Applications and the replaced copy moved to Trash. Receipt: `/tmp/horus-1.13.0-installed.json`.

With Camera On and both audio routes temporarily Off, Record showed Get ready…1 and cancellation returned Studio to Ready without a saved-video footer. A subsequent live recording with Camera/Microphone On and Mac Audio Off completed the countdown. Reopening the controls during startup allowed actual Microphone Off and On changes during capture; both completed without error, and Stop returned Ready/Saved to Downloads. All three source preferences were restored On.

The live **53.541667-second, 2940×1912 H.264/AAC** MP4 was visually checked only in the camera surround: **22s On** has white quiet marks, **32s Off** has no marks, and **40s On** restores white marks. Private camera-crop evidence/metadata is in `/tmp/horus-1.13.0-native-video.json`; no face imagery is included in the repository. The AAC stream was not played.

Camera readiness retains the existing session-running criterion. Extra checks of the real clip at 0 and 0.5 seconds showed underexposed camera imagery before the later clear images. Starting during the countdown provides preparation time, but does not guarantee that hardware exposure has finished settling; no brightness-based image gate was added.
