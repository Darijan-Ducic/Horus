# Horus

A minimal native macOS screen recorder. Your camera stays in a movable circle; the recording is saved as one MP4 in Downloads.

Horus uses a black-on-white mark inspired by the Horus outline, without a central iris or pupil. The interface is monochrome. Typography matches the local Baijiu Machine app: macOS San Francisco via SwiftUI `.system`, with 14-point semibold headings and 12-point regular text. No external font installation is needed.

## Run

Requires macOS 15 or later and Xcode 16 or later to build.

```sh
./scripts/build-app.sh
open build/Horus.app
```

You can copy `build/Horus.app` to Applications. Open `Package.swift` in Xcode to edit the project.

## Use

1. Click **Enable camera**, or go straight to **Record** and grant camera access when prompted.
2. Drag the circle in the placement preview or grab your actual floating camera on the desktop. Both stay synchronized, including while recording.
3. **Microphone** switches your voice on or off. **Mac Audio** switches computer sound on or off. These are the only recording options.
4. Press **Record**. After the countdown, use the floating **Stop** button or the menu bar to finish.
5. Open the completed MP4 from the app or Downloads.

The screen and default camera/microphone are selected automatically. The circle has a fixed size and shape. The preview matches the captured display’s aspect ratio and placement; dragging is clamped to that display. The two audio switches can also be changed while recording; enabling the microphone requests permission if needed. Turning it off stops microphone capture.

The app’s own windows and controls stay out of the recording. Files are encoded as H.264 video with AAC audio, up to 2560 pixels on the long edge at 30 fps. Everything stays on your Mac.

## Permissions

macOS may request Camera, Microphone, and Screen & System Audio Recording access. If screen permission changes, quit and reopen Horus. You can review access in System Settings → Privacy & Security. The development bundle is signed ad hoc; rebuilding may require new permission approval.

The camera never starts merely from opening the app. Click Enable camera or Record to start it. Quitting finalizes an active recording before exiting. Closing the main window keeps the floating controls available. The shortcut **⇧⌘R** works while Horus is active; the floating control and menu bar work while using other apps.

## Verify

```sh
swift test
./scripts/build-app.sh
codesign --verify --deep --strict build/Horus.app
```

Tests cover display geometry and inverse placement, screen/camera H.264 composition, mirrored circular camera positioning and movement, AAC mixing, audio switches, and file recovery. They use synthetic media and do not open camera/microphone hardware or capture the private desktop.

Verified November 23, 2026: 46 tests passed, release build completed, and bundle signature verified. Native UI inspection confirmed the Horus name/mark, monochrome controls, Baijiu Machine typography, English labels/menus and independent switches. The test app was closed afterward. See the [current interface](docs/screenshots/horus-minimal.png).

Technical reference: [Apple’s ScreenCaptureKit sample](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos).
