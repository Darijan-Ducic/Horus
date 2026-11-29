# Inline monitor menu implementation plan

**Goal:** Select up to three named monitors from the main Horus page and start recording without a separate picker.

**Architecture:** ScreenSelection owns eligible options and locking. AppModel publishes the inventory and exposes idle selection. RecordingScreenMenu renders the compact native menu; StudioView shows it only with multiple choices.

**Tech stack:** SwiftUI/AppKit, ScreenCaptureKit, XCTest.

- [x] Add RecordingDisplayOption and default-first, max-three, idle-fallback and frozen-lock behavior in DisplaySelection.swift. Update DisplaySelectionTests.swift for the new accepted workflow and preserve target-loss/mode-change safeguards.
- [x] Update AppModel.swift to select while idle and lock the current choice directly on Record. Remove chooser state and chooser-only methods.
- [x] Add RecordingScreenMenu.swift, wire it above Record in StudioView.swift, remove the sheet and delete ScreenPickerView.swift. Remove modal-specific command labels from WebcamApp.swift. Bump 1.9.0 (21).
- [x] Review the integrated diff. Run swift test; resolve failures before building. Render actual native UI with fixture counts 1/2/3, long names and saved feedback, keeping all controls inside 380 × 405 points.
- [x] Build and verify the signed release. Quit only an idle installed app and replace it using the existing exact-manifest single-copy installer. Verify version/signature/native Ready and restore source preferences. Do not press Record to inspect a menu if only one monitor is physically available.
- [x] Update README and verification evidence; record the cohesive feature in a local commit. No Git remote is configured and no release deployment/push is requested.

Evidence: [final verification](../../verification/2026-11-28-inline-screen-menu.md) records 103 passing tests, native fixture checks and the installed 1.9.0 (21) bundle.
