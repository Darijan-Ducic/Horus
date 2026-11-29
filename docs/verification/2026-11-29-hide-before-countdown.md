# Studio visibility before recording — Horus 1.12.2 (28)

## Change and regression

Studio was previously miniaturized after camera and screen capture had already started. It therefore remained visible during permission preparation and the countdown. AppModel now sets `preparing` and orders Studio out synchronously before scheduling startup. It preserves the scene and window geometry; the late miniaturization is removed. Hide and show share an identifier-first, title-fallback lookup.

The real-model native regression failed on the original code because Studio was still visible before the first await. After the fix it passes and verifies immediate cancellation, reopening the same window, unchanged source/placement preferences, unchanged permission states and unopened camera hardware.

## Automated verification

- Focused native visibility/window/startup/countdown suite: **17 tests, 0 failures**, **0.483 seconds**.
- Full `swift test`: **210 tests, 0 failures**, **58.343 seconds**. The existing countdown tests retain full 1, 2, 3 and START holds and prevent hardware/capture startup until completion, including cancellation and interrupted waits.
- Native policy checks preserve frame, content view, delegate, fixed sizing and movement while hiding only Studio; repeated or missing-window hides are safe.
- Synthetic Retina export: camera overlay **60.05 fps**, screen only **60.40 fps**, maximum PTS gap **0.0183 seconds** in both cases. These are synthetic export checks, not a new recording of the user's screen.
- Independent final source review: no material issues. `git diff --check` passes.

Logs: `/tmp/horus-hide-before-countdown-red.log`, `/tmp/horus-hide-before-countdown-focused.log`, `/tmp/horus-1.12.2-tests.log`.

## Build, installation and native acceptance

Signed release build passed in **10.69 seconds**. `/Applications/Horus.app` is **1.12.2 (28)**, passes strict signature verification, retains the existing Apple Development designated requirement, and exactly matches the built file manifest. The build copy was moved into Applications and the replaced copy moved to Trash. Receipt: `/tmp/horus-1.12.2-installed.json`.

Native UI acceptance started from Ready with all three sources On. For the cancellable countdown check, sources were temporarily Off. After clicking Record, the native UI changed from Studio to Recording controls showing **Get ready… 1**, with Studio hidden. The keyboard cancel command restored Studio to Ready, with no saved-video footer. This check deliberately cancelled during the countdown; it does not claim a full new live recording. All three source preferences were then restored to On; Studio showed its editable camera placeholder. No audio playback or camera/microphone capture was used.
