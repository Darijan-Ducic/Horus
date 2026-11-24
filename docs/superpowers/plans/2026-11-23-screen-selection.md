# Horus screen selection and camera visibility

**Goal:** Record one chosen physical screen and show the floating camera only during active recording.

**Architecture:** Model the connected screen inventory separately from the locked capture target. AppModel owns the selection/startup flow; the existing placement geometry supplies the chosen display bounds. A compact SwiftUI sheet chooses the target only when multiple screens are connected.

**Behavior:** Record with one screen starts normal preparation and countdown. With multiple screens, it opens Choose a screen; selecting a screen updates the placement preview, Confirm starts countdown and Cancel returns to the studio. Selection cannot change during preparation or capture. Hotplug updates the chooser; losing or changing the target during a recording stops safely rather than switching. Countdown, controls, camera panel and video use the same screen. The floating camera appears after successful recording startup and disappears on stop, cancel, failure or disconnect. Enabling the studio preview never shows a desktop camera.

- [x] Add a testable screen selection model with stable IDs and current screen frames/names. Verify single automatic selection, multiple explicit choice, retained selection, unavailable confirmation and target disconnect.
- [x] Integrate inventory and chooser state into AppModel's Record/Cancel/Stop and display notification paths. Resolve a fresh target before preparing and retain it throughout awaited startup.
- [x] Add a monochrome Choose a screen sheet to StudioView, using the existing pencil material and SF text. Keep names/numbers, a layout map, camera placement, Cancel and Record. No automatic permission/hardware request before confirmation; explicitly enabling the studio preview remains possible inside the chooser.
- [x] Gate desktop camera visibility on actual recording, hide on stop and idle, and clamp placement/normalization to the locked target. Review all visibility paths and test attempts to drag across adjacent or negative-coordinate screens.
- [x] Run focused tests and the full media suite, release build and signature check. Review cancellation and topology races. Install the verified update and inspect the two-screen chooser with available hardware; record real multi-screen/TCC limits explicitly.

Runtime verification: both real screen names and arrangement, selection changes, relative camera positioning, cancellation and unlocked selection after a rejected start were exercised. A native preview sizing issue was corrected and rechecked in the installed release. A single-screen setup and cross-monitor bounds are covered by synthetic tests; real recording, countdown and desktop dragging cannot yet be exercised because screen recording access is still disabled in macOS.
