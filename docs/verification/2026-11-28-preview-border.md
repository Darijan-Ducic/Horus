# Camera preview border — November 28, 2026

Horus 1.6.2 (10) groups the clipped circular preview and white ring before applying the shadow. The preview canvas has an explicit size and clips its content. Its one-point border is drawn last as a non-interactive overlay, above the moving camera and its shadow. Studio and screen picker share this view; placement math and drag coordinates are unchanged.

## Report and reproduction

The user's crop and a native screenshot showed a crisp camera-width horizontal line immediately above the inactive circle after it had been moved to the center. The real rectangular preview border was elsewhere. Restarting the unchanged 1.6.1 app returned the camera to its default corner without the extra line.

ImageRenderer and offscreen NSHostingView probes using the actual view source did not reproduce the extra line, including observed placement changes through default → center → top → center. These probes therefore do not establish the exact compositor cause or that grouping alone resolves the reported artifact. The change isolates the circular shadow and guarantees that moving content cannot paint over the final outer border.

## Verification

- `swift test --filter OverlayGeometryTests`: **27 passed, 0 failed**, including corner limits, clamping, preview/desktop anchor round trips, top-left coordinate conversion and cross-monitor constraints.
- Ten updated-source renders at 264 × 165 and 110 × 200 points, each at center and four corners. Visual inspection shows correct circle placement and clipped shadows; pixel inspection reports zero gaps in the opaque black perimeter. Model/services were replaced with inactive mocks, without starting hardware. [Top-right landscape render](../screenshots/horus-preview-border.png).
- Release build completed. Strict signature checks passed for the build, staged bundle and installed `/Applications/Horus.app`. The normal Apple Development signing requirement matches the previous app, preserving its identity. Every installed regular file matches the release bundle's SHA-256 manifest. The previous app is retained under ignored `build/install-backups`.
- Native updated app opens in Ready with camera off and a clean preview at the default corner. No recording, microphone capture or playback was started for these checks.
- Independent source review found no blocking issues with clipping, gesture hit testing, coordinate mapping, shared screen-picker layout or the native camera preview. No `.drawingGroup()` was introduced.

## Pending on-screen acceptance

Native coordinate drags were unavailable: the computer-use service returned `noWindowsAvailable` while accessibility actions and window snapshots remained available. The user has been asked to drag the installed 1.6.2 circle through the center and against the top boundary, and report whether the stray line returns. That confirmation is still pending. Active-camera rendering was not re-exercised in this task.
