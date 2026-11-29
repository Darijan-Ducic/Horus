# Balanced Camera Minimum Implementation Plan

**Goal:** Apply the approved Balanced minimum of 150 points; keep the maximum at 360 and the default at 220.

**Architecture:** Keep the shared circular-camera geometry as the single limit source for Studio, floating camera and recording. Change only the lower diameter limit and existing boundary fixtures. Preserve display fitting, circular dragging and edge resizing.

**Tech Stack:** Swift, Core Graphics, XCTest, native signed macOS app.

## Implementation and verification

- [x] In `Sources/Webcam/Models/CameraResizeGeometry.swift`, set `static let minimumDiameter: CGFloat = 150` and make the small-display fitting comment refer to the configured minimum.
- [x] Update existing `CameraResizeGeometryTests` boundaries to clamp 120 and 149 to 150, accept 150 and 151, and reverse an inward drag from its 150 minimum back to 152. Keep the 360 maximum and 220 default assertions. Use 150 for the minimum-size display placement fixture.
- [x] Update existing native canvas, border gesture and model fixtures to expect the new shared minimum. Preserve unrelated 120-point synthetic-rendering and pointer coordinates.
- [x] Run `swift test`: 232 existing geometry, model, native UI and recording cases passed without using devices.
- [x] Set `Resources/Info.plist` to 1.13.2 (32), run `./scripts/build-app.sh` with the existing Apple signing identity, and strictly verify the bundle signature.
- [x] Inspect the installed app state, quit the idle app, and replace it with the exact signed build using the existing single-copy installer. Same signer, exact contents and native Ready state verified.
- [x] Commit only this change and its verification record locally. Previous final voice acceptance remains a separate pending check.
