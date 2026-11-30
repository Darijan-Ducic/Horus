# Recording Shortcut Implementation Plan

**Goal:** Start, cancel or stop recording with Command+R while Horus is active, preserving other apps’ shortcuts.

**Architecture:** Assign Command+R to the existing SwiftUI Recording menu command. Reuse AppModel.toggleRecording and its current settings/countdown/stop flow. Keep the existing saving disabled state. Remove the Studio button’s duplicate key equivalent so one native menu owns the action. There is no global input registration or background interception.

**Tech Stack:** Swift, AppKit/SwiftUI, XCTest, stable-signed macOS app.

## Tasks

- [x] Replace the Recording menu key equivalent with `.keyboardShortcut("r", modifiers: .command)` and replace the Studio button key equivalent with `.help("Start or stop recording with ⌘R while Horus is active.")`.
- [x] Document that another foreground app retains its normal shortcuts, including browser Reload. Bump the app to 1.14.0 (35).
- [x] Ignore repeated key-down events in the Recording command and guard `.stopping` in the shared toggle, alongside disabled controls.
- [x] Review the final diff and run existing recording-countdown, Studio-layout and window-policy regression tests; build the signed app.
- [x] Install with the existing signing identity. In native Horus, verify Command+R starts, cancels the countdown and stops/saves; check holding the shortcut and another app’s Command+R. Restore all sources On, Ready.
- [ ] Record exact verification evidence, commit only reviewed task files, push to the private main branch after checking deployment configuration, and verify remote commit equality.
