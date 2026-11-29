# Inline monitor menu — Horus 1.9.0 (21)

Verified November 28, 2026.

## Selection policy and recording flow

The main studio now offers the first three available monitors, with Screen 1 initially selected. The entire Screen row is hidden with one monitor. Open menu labels combine a number with the name supplied by macOS, such as `Screen 2 · ARZOPA`; closed labels stay compact. The former chooser sheet and its second Record action are removed.

Selection uses physical display IDs. An eligible idle choice survives an inventory refresh before Record; missing or ineligible idle choices fall back to the first monitor. Record locks the selected target and begins the existing `1 → 2 → 3 → START` sequence directly. Selection is disabled during preparation, countdown, capture and saving. The full inventory is retained for validating a locked target, even though the menu offers at most three choices. Disconnection or a geometry/resolution change still stops capture rather than retargeting another monitor.

The 16 display-selection tests cover defaults, names, the three-choice limit, Screen 2 surviving refresh and locking, idle fallback, stable locked option numbering, and target loss/mode changes. Read-only integration review found no actionable defects in selection or startup wiring.

## Native menu and layout

The compact outlined control uses a native NSPopUpButton with a separately drawn SwiftUI label. Its actual menu entries retain full names; a separate closed-cell item supplies `Screen N`. Native items carry physical display IDs and exactly one selection checkmark, and the accessibility value and tooltip identify the full monitor name.

An initial SwiftUI Menu discarded the custom border and chevron. Actual hosted rendering also exposed a truncated label and SwiftUI overriding the native control's disabled state. The final component uses complete short-label metrics, explicit SwiftUI disabling and zero native alignment insets. These corrections were rerendered and inspected.

The final actual StudioView fixture run covered one monitor, two/default Screen 1, three/selected Screen 2, saved feedback, long monitor names and busy recording. All six content frames and fitting sizes were exactly 380 × 405 points. The outlined control was exactly 114 × 30 points. Short labels, border, chevron, source controls and saved footer fit without clipping. Owned native target/actions changed the selected physical ID, compact title, accessibility value and checkmark while preserving full menu titles. A disabled hosted control and its items rejected forced selection.

Seven native-menu tests also passed independently, including a permanent regression test for the hosted SwiftUI disabled-state bug. The helper explicitly initializes NSApplication so native target/action dispatch works without relying on other tests. Six tests use unattached native controls; the hosted test uses an invisible window and rejects forced selection after SwiftUI applies its environment. No window or popup is shown.

Fixture windows remained invisible, camera sessions had no inputs and were not running, and no test audio was played. The native popup was never presented; an open-menu screenshot or physical multi-monitor mouse/keyboard interaction is not claimed. The available hardware inventory contained only **Built-in Retina Display**, 1470 × 956 points. Multiple-monitor cases used fixture inventories with production UI code.

## Regression checks

The final complete `swift test` run passed **103 tests, 0 failures**, in 34.986 seconds. This includes camera placement/composition, display-target safety, the countdown gate and saved H.264/AAC verification of all eight source combinations. The final menu component's production source hashes matched the offscreen fixture report. `git diff --check` passed.

## Release and installed app

The final release build completed in 7.71 seconds. Both the built and installed bundles passed deep, strict signature validation using the existing Apple Development identity and unchanged designated requirement. No privacy approvals were reset.

The previous installed app was observed **Ready**, with Camera Off / Microphone On / Mac Audio On, then quit normally. The single-copy installer verified the built bundle, moved it to `/Applications/Horus.app`, compared every installed file with the built manifest and moved the replaced bundle recoverably to Trash. No build/Horus.app copy remained. Common application, user application, Desktop, Downloads and build locations contained only the active `/Applications/Horus.app` bundle for this identifier; Spotlight also returned only this path.

The installed version is **1.9.0 (21)**. Reopening it showed Ready with no Screen row for the single physical monitor. Camera Off / Microphone On / Mac Audio On were restored and verified in the native interface. Record was not pressed and no new private recording was created for this UI change.

## Evidence

- Full suite: `/tmp/horus-1.9.0-final-tests.log`
- Isolated native-menu tests: `/tmp/horus-1.9.0-menu-tests.log`
- Final build: `/tmp/horus-1.9.0-build.log`
- Native fixture report and production source hashes: `/tmp/horus-inline-monitor-layout-20261128/QA-summary.md`
- Fixture render log: `/tmp/horus-inline-monitor-layout-20261128/render.log`
- Native layout board: `/Users/darijan/.codex/visualizations/2026/11/23/01a20a23-1e66-7633-afc7-4d506ef249a6/horus-inline-monitor-installed-layout.png`

The repository has no configured Git remote; this feature is recorded in a local commit.
