# Fixed studio window — November 28, 2026

Horus 1.6.5 (13) keeps the accepted normal opening shape. Studio content is fixed at **380 × 405 points**, producing the observed **380 × 433-point** native window with its title-bar area. The user's screenshot showed an undesired compressed window and was not used as the target size.

## Change

The previous preview used a flexible GeometryReader under an aspect-ratio modifier. Fixed width plus `.windowResizability(.contentSize)` still allowed the user to shrink its height, leaving a tiny preview. The studio now supplies a fixed content frame and default size, and disables restoring a previously deformed frame.

Supported macOS 15 resize, full-screen and background-drag controls are disabled. A native background configuration also disables title-bar movement, resizing, zoom and tiling, removing conflicting collection flags first. It preserves the window's delegate, close/minimize behavior and geometry. A weak, deferred reapplication handles SwiftUI's later window setup without retaining a detached window. The invisible configuration cannot receive hits or accessibility focus.

Only the studio window is configured. Native camera dragging and the recording model remain unchanged. Close/minimize controls remain enabled, including the programmatic minimization used when recording starts.

## Verification

- `swift test --filter 'StudioWindowPolicyTests|CameraPlacementCanvasTests'`: **13 passed, 0 failed** (four window-policy tests and nine native-camera tests). These cover flags, geometry/delegate preservation, idempotence, late configuration, detach/reparent handling, and native camera drag/click/mask/session behavior.
- Release build and strict signature verification pass. The installed bundle uses the same Apple Development signing requirement and exactly matches the release file manifest. The built app was moved into Applications, leaving no launchable build/staging copy; the replaced app went to Trash.
- Native About displays **Horus Version 1.6.5 (13)**. The app opens in the normal shape despite the old compressed frame. Accessibility reports its zoom button disabled and minimize enabled. The Window menu disables Zoom, Fill, Center, all Move & Resize actions, full-screen tiling and moving to another display.
- Actual drag attempts at the lower edge, right edge, title bar and empty background did not resize or move the window. Core Graphics metadata before and after all attempts is identical: origin **(545, 233)**, size **380 × 433**, same window ID. Those coordinates describe this test machine, not a hardcoded application position.
- Two actual horizontal camera drags moved only the circle; the window bounds stayed unchanged. The camera was returned to its initial lower-right position without being activated. The app stayed Ready with both audio switches On; no camera capture, recording or playback was started in this run.
- Offscreen layout QA uses actual studio source/logo with inactive service/model mocks. Ready and saved-file feedback both fit **380 × 405** without clipping. Their previews retain the screen aspect ratio at **254 × 165** and **201 × 131** respectively. [Saved-file layout proof](../screenshots/horus-fixed-window-saved-layout.png). This is layout evidence, not a new recording/export test.
- Independent review found no blocking issues. The verification About dialog was closed; the user's single studio window remains open in the normal shape.

Spotlight reports only `/Applications/Horus.app`; LaunchServices has one active record outside Trash, build 13. Fifteen older Trash records are launch-disabled. No stale build or staging paths remain registered.
