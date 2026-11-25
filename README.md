# Horus

A minimal native macOS screen recorder. Your camera stays in a movable circle; the recording is saved as one MP4 in Downloads.

Horus uses a black-on-white mark inspired by the Horus outline, without a central iris or pupil. The monochrome interface uses squared controls with a stable pencil texture across black fills, including behind Record. Typography matches the local Baijiu Machine app: macOS San Francisco via SwiftUI `.system`, with 14-point semibold headings and 12-point regular text. No external font installation is needed.

The menu bar uses the same Horus mark as a transparent native template, adapting to light and dark menu bars. The logo remains visible while recording, with a small recording dot beside it.

## Run

Requires macOS 15 or later and Xcode 16 or later to build.

```sh
./scripts/build-app.sh
open build/Horus.app
```

You can copy `build/Horus.app` to Applications. Open `Package.swift` in Xcode to edit the project.

## Use

1. Click **Enable camera** for a live preview inside the studio, or go straight to **Record** and grant camera access when prompted. The desktop camera appears only once recording begins.
2. With multiple connected screens, **Record** opens **Choose a screen**. Select a screen using its name or physical layout, position the camera in its preview, then confirm **Record**. A single screen is selected automatically.
3. **Microphone** switches your voice on or off. **Mac Audio** switches computer sound on or off. Each switch shows **On/Off** and moves its thumb between contrasting states. These are the only recording options.
4. Press **Record**. After camera and permission preparation, a large **3, 2, 1** appears in the center of your display for three seconds. You can arrange other apps while it counts. **Cancel** stops startup; the floating **Stop** button or menu bar finishes a recording.
5. Open the completed MP4 from the app or Downloads.

The default camera and microphone are selected automatically. The circle has a fixed size and shape. The preview matches the chosen screen’s aspect ratio and placement. Dragging the preview or actual floating camera stays synchronized during recording; the desktop circle is clamped to the chosen physical screen and cannot move onto another one. It remains available across virtual desktops on that screen. The two audio switches can also be changed while recording; enabling the microphone requests permission if needed. Turning it off stops microphone capture.

The countdown disappears before capture starts. The app’s own windows and controls stay out of the recording. Files are encoded as H.264 video with AAC audio, up to 2560 pixels on the long edge at 30 fps. Everything stays on your Mac.

## Permissions

macOS may request Camera, Microphone, and Screen & System Audio Recording access. If screen permission changes, quit and reopen Horus. You can review access in System Settings → Privacy & Security. The development bundle is signed ad hoc; rebuilding may require new permission approval.

The camera never starts merely from opening the app. Enable camera shows only the studio preview. The desktop circle stays hidden during preparation and the countdown, and disappears as soon as you stop or cancel. If the chosen screen disconnects or changes layout/resolution during capture, Horus stops and preserves the captured video. Quitting finalizes an active recording before exiting. Closing the main window keeps recording controls available during capture. The shortcut **⇧⌘R** works while Horus is active; the floating control and menu bar work while using other apps.

## Verify

```sh
swift test
./scripts/build-app.sh
codesign --verify --deep --strict build/Horus.app
```

Tests cover screen selection and locked targets, display disconnect/mode changes, cross-monitor camera bounds, inverse placement, screen/camera H.264 composition, mirrored camera movement, AAC mixing, audio switches, file recovery, and the three-second countdown gate and its cancellation. They use synthetic media and do not open camera/microphone hardware or capture the private desktop.

Verified November 23, 2026: 62 tests passed, release build completed, and bundle signature verified for Horus 1.5.0 (6). Native inspection exercised the chooser with Built-in Retina Display and ARZOPA, selection changes, camera placement, cancel, and returning to selection after a failed start. Live studio camera preview was exercised; desktop window inspection showed no camera panel during preview/preparation. End-to-end screen/audio capture on this Mac remains pending local approval of Screen & System Audio Recording; the actual attempt stopped at that permission check. Synthetic export tests are not a substitute for that hardware check. The selected visual direction is [02 Worked](docs/design-explorations/2026-11-23-pencil-options/horus-pencil-options.png).

November 25, 2026: Horus 1.5.1 (7) introduced the corrected menu bar logo. Native template rendering verified transparent paper, an empty eye center, preserved proportions and light/dark tinting at 18 points high. Release build and bundle signature checks passed.

Horus 1.6.0 (8) updates the audio switches. All **63 tests** pass, including a new queued-audio mute test that decodes the final mixed MP4. The release build is installed and signature-verified. See [audio verification evidence and remaining hardware checks](docs/verification/2026-11-25-audio.md).

Technical reference: [Apple’s ScreenCaptureKit sample](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos).
