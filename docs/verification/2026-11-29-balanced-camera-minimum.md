# Balanced camera minimum — Horus 1.13.2 (32)

The user approved Balanced from the proportional size comparison. The shared circular-face minimum is now **150 points**, up from 120. Maximum remains **360**, default remains **220**, and the white ring scales with the circle. Border resizing, interior dragging and display fitting use the same geometry. Tiny displays still proportionally fit the entire artwork; no persistent diameter preference needs migration.

Updated existing test fixtures for exact lower boundaries, minimum reversals, native canvas/border gestures and model clamping. No new test suite or capture behavior was introduced. README usage now describes 150–360; historical release records retain their original limits.

- Full `swift test`: **232 tests, 0 failures**, 62.311 seconds. Log `/tmp/horus-1.13.2-tests.log`.
- Stable-signed release build passed; Swift production build 9.41 seconds. Log `/tmp/horus-1.13.2-build.log`.
- Replaced the idle installed app with the exact signed build. Same designated signer, strict signature validation and file-manifest equality passed. Receipt `/tmp/horus-1.13.2-installed.json`; replaced copy remains recoverable in Trash.
- `/Applications/Horus.app` is **1.13.2 (32)**. Native inspection shows Ready, all three source switches On, fixed Studio and editable camera-position placeholder. No recording was started for this size update.

The previous recording-flow audit's final spoken acceptance without comparison capture remains pending. This release does not claim to close that separate physical-microphone check.
