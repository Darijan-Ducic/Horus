# Camera sources and movable fixed-size studio — 2026-11-28

## Behavior

Horus 1.7.2 (17) starts with Camera, Microphone and Mac Audio On. Opening the studio starts its camera preview. The floating desktop circle remains limited to actual recording. Screen capture is always included.

Camera Off stops the camera session, hides both circles and synchronously closes the movie compositor's camera gate. A screen-only recording bypasses camera startup and camera permission checks. Turning Camera On during capture waits for a ready camera before showing or recording it. An Off, Stop or newer enable request invalidates stale startup completions. Normal Stop preserves an already enabled camera through the writer's final frame.

The studio remains 380 × 405 points of content. Native movement and background dragging are enabled; resizing, zoom and full screen remain disabled. The header uses SwiftUI WindowDragGesture with a rectangular hit region and window-activation events, so the gesture is attached at the same layer that handles the header. The native camera canvas owns its mouse drag, so moving the circle does not move the studio.

## Automated verification

`swift test` passed all **86 tests, zero failures**, in 93.326 seconds. The isolated CameraToggleExportTests run also passed all 3 tests in 6.805 seconds. Synthetic media tests encode and decode H.264 output without opening camera/microphone hardware or capturing the desktop. Tests cover initial Camera Off, On → Off → On, and Off applied to a render already queued while a camera frame remains available. Native tests cover hidden/detached/noninteractive Camera Off, cancellation of in-flight circle gestures, independent camera dragging and window restrictions.

An intermediate native-overlay implementation passed 16 focused tests but failed installed dragging. A header-only NSHostingView probe showed that the overlay had the correct 336 × 26-point frame, while plain hosting-view hit testing returned the hosting view. This probe did not exercise SwiftUI’s internal event dispatch and does not prove the production failure’s cause. The direct-event forwarding test did not cover this boundary; that overlay and test were removed. After the SwiftUI gesture replacement, all **15 final focused window-policy/native-camera tests** passed with zero failures in 3.395 seconds.

An initial test used a fixed 250 ms phase and failed on cold compositor startup: it assumed several encoded frames had completed. Instrumentation confirmed Off preceded the first camera provider read; decoded frames correctly reflected the current switch state. The final verification waits for actual encoded frames before changing phases; pixel assertions remain unchanged.

## Installed-app verification

Camera acceptance ran against installed 1.7.0 (15), with the same camera/recording code as 1.7.2. Native inspection confirmed all three switches On after launch, a live studio preview and no desktop Camera panel before recording. Camera Off removed the preview and showed Screen only. The chooser retained explicit Built-in Retina Display selection and showed Screen preview without a circle.

A Camera-Off session displayed Starting in 3, recorded with no desktop Camera panel, and saved a 19.978-second MP4. The file contains 1470 × 956 H.264 video and stereo 48 kHz AAC. Decoded audio was non-silent (overall RMS approximately −40.69 dBFS); this does not isolate the individual microphone and Mac Audio routes.

A second 52.517-second session exercised Camera On → Off → On without stopping recording. Window inspection showed the floating Camera panel visible with On and hidden while recording controls remained visible with Off. Decoded crops at 12 seconds, 34 seconds and the final 0.1 seconds confirmed a circular face, screen only, and a circular face again. Both files finalized normally in Downloads. Private test media is excluded from Git.

Native screenshots verified the three English pencil switches fit the unchanged studio frame, including Saved to Downloads feedback. Camera dragging changed its position without changing the native studio frame.

Automated header/native-titlebar drags left the studio frame unchanged, including with the supported SwiftUI gesture in 1.7.2. A frame read before accessibility inspection also remained unchanged, ruling out the inspection restoring its origin. Studio circle dragging worked at the same screenshot scale. Independent pointer metadata reported the real pointer on the other physical display while these app-local events targeted the studio, so this automation does not establish whether physical window dragging fails. The source contains no studio position reset or remaining movement lock. Physical-mouse acceptance was requested from the user; it remains pending. Gesture usage follows [Apple’s WindowDragGesture documentation](https://developer.apple.com/documentation/swiftui/windowdraggesture).

No privacy approvals have been reset. The final 1.7.2 (17) release build passed in 27.73 seconds and was installed with exact bundle-file matching and strict signature verification. Installation uses the existing stable signing identity and replaces the single active Applications bundle; previous bundles remain recoverable in Trash.

The two private acceptance MP4s were moved to Trash after inspection; temporary face crops were removed. No test recording or floating desktop camera remains active.

Final read-only duplicate audit: Spotlight indexes only /Applications/Horus.app; LaunchServices has one active outside-Trash record for build 17, 19 launch-disabled Trash records and no stale paths. No build/staging app bundle remains. Strict/deep signature validation passed.
