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

At the initial check, native coordinate drags were unavailable: the computer-use service returned `noWindowsAvailable` while accessibility actions and window snapshots remained available. The user subsequently supplied a screenshot confirming the same line in 1.6.2 after dragging. The border protection did not resolve that artifact.

## Follow-up: 1.6.3 (11)

Once the window was available for native input, dragging the already affected 1.6.2 preview moved the line along with the camera. Moving the pointer away and pressing Escape did not clear it. Enabling the actual camera at the same position retained the line after live pixels appeared, excluding the inactive pencil texture as its sole cause.

The next probe removed only `.help("Drag to move your camera")` from the positioned camera. Three native inactive-camera drags (upward, downward and into the top limit) and two live-camera drags were visually clean. The accessible movement label and named Enable camera action remained; only the native Help property disappeared.

A fresh comparison build reintroduced the help attachment. Its first two automated vertical drags were also clean. Therefore removal of help is a narrowly scoped mitigation candidate, **not a confirmed diagnosis**: restart or physical-pointer event state remains a confound. The automated loop can exercise movement, but does not yet reproduce the user's fresh-state trigger reliably. Pure ImageRenderer/NSHostingView snapshots remain insufficient for this bug.

Version 1.6.3 (11) retains the help removal for physical-mouse acceptance. `swift test --filter OverlayGeometryTests` passes all **27 tests**, with zero failures; no geometry, camera capture, recording or audio code changed. The user must confirm the formerly reliable vertical-drag trigger before this artifact is marked resolved. No new recording or audio playback was started; the brief live camera check was stopped through graceful app shutdown.

The final release was built and installed with the same Apple Development designated requirement. Strict signature and installed-file manifest checks passed. The build bundle was moved into Applications so it does not leave an extra development app; replaced diagnostic bundles were sent to Trash. Native About displays **Horus Version 1.6.3 (11)**, and the inactive camera keeps its accessible movement label and Enable camera action without a Help property. The Ready window remains open only for the requested physical-mouse check.

## Native canvas rewrite: 1.6.4 (12)

The user confirmed that 1.6.3 still shows the line, then clarified that **moving left/right** triggers it. The earlier vertical checks were the wrong acceptance scenario. The removal of help and the earlier compositing change did not resolve the report.

`CameraPlacementCanvas` now owns a fixed AppKit canvas, an opaque white backing, a final black screen border and a movable native layer tree. Its circular content mask and inset white ring use explicit ellipse paths; its shadow has a separate ellipse path. Native mouse events update the bubble frame with implicit animations disabled and request a redraw of the whole small canvas. The moving SwiftUI clip/compositing/shadow/position/gesture stack has been removed. The static Enable camera button remains in SwiftUI.

The existing `OverlayGeometry` and `AppModel.moveCamera` remain the placement authority, preserving the 24-point display-scaled inset and continuous updates to the floating camera/recording compositor. Each canvas owns only its own video preview connection; dismantling it does not stop a shared camera session. The native view never starts capture. Accessibility retains its movement instructions, named Enable camera action and standard button press.

`swift test --filter 'CameraPlacementCanvasTests|OverlayGeometryTests'`: **36 passed, 0 failed**. Nine tests exercise the actual native view's horizontal reversal and clamping, circular hit region in an offset parent, click versus drag, cancellation when movement is disabled, mask/shadow paths after resize, redraw requests, accessible activation and shared-session teardown. These tests do not display a window or start camera capture. The existing 27 placement tests also pass. Independent review found no remaining blocking issues.

Release build 1.6.4 (12) and strict signature verification pass. The verified update is staged in a hidden build directory to avoid another launchable development copy. Installing it and checking actual horizontal motion remain pending: native UI control returned `cgWindowNotFound` / `frontmostApplicationChanged`, preventing a safe normal Quit of the still-running 1.6.3 process. The user has been asked to quit Horus before replacement. No process was forcibly terminated. The update is not marked installed or the artifact resolved at this checkpoint.

Offscreen appearance QA of the actual native canvas at 264 × 165 points, centered and at all four corners, shows the grain, icon, circular mask/white ring, elliptical shadow and intact black border. [Native inactive preview](../screenshots/horus-native-preview.png). These captures use empty, stopped sessions and are appearance evidence only; they do not replace interactive horizontal testing.
