# Desktop camera visibility — Horus 1.12.3 (29)

## Cause and correction

The camera was present in the saved movie, but its native desktop panel lacked the AppKit role for joining other applications' window sets. Runtime evidence showed a running camera, correct selected-screen panel frame and settled preview geometry, with no intervening hide callback. The panel was occluded while Horus was inactive and became unoccluded when Horus activated before Stop.

Adding only `.canJoinAllApplications` to the shared overlay factory made the camera unoccluded while Horus remained inactive. Native UI inspection then returned the Camera window and its live circular feed with the signal ring. The installed SDK's `NSWindow.h` documents this role for floating windows/system overlays joining other applications' sets and fullscreen spaces. Existing Space/fullscreen behavior, window level and nonactivating style are preserved.

The factory is internally static so tests exercise actual panel creation without opening a camera. Camera capture, writer composition, lifecycle and geometry code have no changes.

## Verification

- Actual factory regression: removing the role produced **1 expected failure in 2 tests**. Restoring it passes within the full suite.
- Full `swift test`: **212 tests, 0 failures**, **73.106 seconds**. Synthetic Retina exports retain **60.25 fps** with camera overlay and **60.40 fps** screen only, maximum PTS gap **0.0183 seconds**.
- Independent final review found no blocking issues; `git diff --check` passed. Temporary geometry logging was removed from production and the diagnostic geometry fixture replaced with the focused factory tests.
- A saved live A/B recording was checked at its camera crop: the circular camera is present in the **2940×1912 H.264** MP4. Only the isolated camera crop was visually inspected; no audio was played.
- Final signed release build passed in **9.85 seconds**. `/Applications/Horus.app` is **1.12.3 (29)**, retains the established signer and exactly matches the build manifest. The build copy was moved into Applications; the replaced copy is recoverable in Trash.
- Final installed acceptance, without diagnostic code: Camera On, both audio sources temporarily Off; Record hid Studio and showed the countdown. After startup the native Camera window showed the live circular feed on the desktop. Stop removed that window and returned Studio to Ready with Saved to Downloads. All three source preferences were restored On; Studio retained its idle camera placeholder.

Logs and receipt: `/tmp/horus-camera-overlay-role-red.log`, `/tmp/horus-1.12.3-tests.log`, `/tmp/horus-1.12.3-build.log`, `/tmp/horus-1.12.3-installed.json`. Private A/B camera-crop verification metadata is in `/tmp/horus-camera-overlay-video-check.json`; no camera imagery is included in the repository.
