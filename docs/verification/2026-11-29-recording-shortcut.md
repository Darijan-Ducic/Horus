# App-local Command+R recording shortcut

## Scope

Horus 1.14.0 (35) uses Command+R while Horus is active. Other foreground apps retain their normal key equivalents, including browser Reload. The existing Recording menu owns the only shortcut binding and uses the current AppModel settings and start/cancel/stop flow. The Record button shows an English help string without a second binding. Repeated key-down events are ignored, and the shared toggle ignores the saving state.

No global hotkey registration, event tap, input monitor, additional permission, source routing or camera/audio processing change is included.

## Automated verification

- `swift test --filter 'RecordingCountdownTests|RecordingStudioVisibilityTests|StudioLayoutStabilityTests|StudioWindowPolicyTests'`: 14 tests, zero failures (1.978 seconds).
- Stable-certificate release build: passed (31.73 seconds).
- Independent review: no actionable findings; app-local ownership, duplicate removal, repeat filtering and saving guard inspected.
- `git diff --check`: passed.

## Installed-app verification

- Installed `/Applications/Horus.app` reports 1.14.0 (35). Strict signature validation passed, its designated requirement matches the previous installation, and the installed file manifest exactly matches the signed build. The build copy was moved into Applications; the previous bundle is recoverable in Trash.
- With Camera, Microphone and Mac Audio temporarily Off, holding Command+R for 1.2 seconds advanced to “Get ready… 2” without a second toggle. A later Command+R stopped the resulting capture and returned to Studio with “Saved to Downloads”. This also exercised command delivery after Studio hid for recording.
- A separate rapid sequence observed “Get ready… 1”, then a second Command+R returned directly to Ready with no saved-file indicator: countdown cancellation succeeded.
- With Chrome active, Command+R refreshed its New Tab content; Horus remained Ready. No browser shortcut was intercepted. The temporary extra test tab was absent at final inspection; the original browser tab was retained.
- Final installed Studio inspection: Ready, Camera On, Microphone On, Mac Audio On. Record help displays the app-local Command+R instructions.

The saved-file indicator was verified through the installed UI; this shortcut-only check does not claim an additional decoded-media/audio acceptance run. The prior complete source/audio acceptance is documented in the full-flow audit. No recording files or private screen contents are committed.
