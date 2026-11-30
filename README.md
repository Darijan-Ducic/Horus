# Horus

A minimal native macOS screen recorder. Your camera stays in a movable circle; the recording is saved as one MP4 in Downloads.

Horus uses a black-on-white mark inspired by the Horus outline, without a central iris or pupil. The monochrome interface uses squared controls with a stable pencil texture across black fills, including behind Record. Typography matches the local Baijiu Machine app: macOS San Francisco via SwiftUI `.system`, with 14-point semibold headings and 12-point regular text. No external font installation is needed.

The menu bar uses the same Horus mark as a transparent native template, adapting to light and dark menu bars. The logo remains visible while recording, with a small recording dot beside it.

The studio keeps its normal opening size. Drag the Horus header to move it; manual resizing, zoom and full screen remain disabled. Dragging the camera circle moves only the camera, inside the preview or on the selected recording screen.

## Run

Requires macOS 15 or later and Xcode 16 or later to build.

```sh
./scripts/build-app.sh
open build/Horus.app
```

You can copy `build/Horus.app` to Applications. Open `Package.swift` in Xcode to edit the project.

The build script automatically selects a signing identity when exactly one valid **Apple Development** or **Developer ID Application** identity is available. With multiple matching identities, it stops before building and asks you to choose explicitly. List your identities and set the full certificate name or SHA-1 hash:

```sh
security find-identity -v -p codesigning
HORUS_CODE_SIGN_IDENTITY="<certificate name or SHA-1 hash>" ./scripts/build-app.sh
```

The selected certificate uses its normal signing requirements. Use the same stable identity across rebuilds to retain privacy approvals. If no matching identity is available, the script falls back to ad-hoc signing and warns that rebuilding may invalidate Camera, Microphone, and Screen Recording approvals.

## Use

1. **Camera**, **Microphone** and **Mac Audio** start **On**. The Studio shows an editable camera-position placeholder and leaves the camera hardware off. The live desktop camera appears only once recording begins.
2. With two or more connected screens, a **Screen** menu appears above Record. Screen 1 is selected initially. Open the menu to choose up to three monitors by number and name, such as **Screen 2 · ARZOPA**. With one screen, the menu is hidden and that screen is selected automatically.
3. **Microphone** switches your voice on or off. **Mac Audio** switches computer sound on or off. Turn **Camera** off to record only the screen and selected audio, with no camera circle. Each switch shows **On/Off** and moves its thumb between contrasting states.
4. Press **Record** to use the selected monitor directly. After permission preparation, a large **1 → 2 → 3 → START** appears in the center of your display. Each number stays for one second, followed by a half-second START. After the overlay disappears, Horus starts the selected camera and recording. You can arrange other apps while it counts. **Cancel** stops startup; the floating **Stop** button or menu bar finishes a recording.
5. Press **⌘R** while Horus is active to start with the current settings, cancel the countdown, or stop and save. It is ignored while saving. When another app is active, its shortcuts work normally, including browser Reload.
6. Open the completed MP4 from the app or Downloads.

The default camera and microphone are selected automatically. Microphone follows the macOS-selected input, including headphones, with its own capture session independent of Mac Audio. The camera stays circular: drag its border inward or outward to resize between 150 and 360 points, or drag inside to move it. It starts at 220 points. The pointer changes at the edge, with no visible resize handles. The placeholder matches the chosen screen’s aspect ratio and placement. Resizing or moving it or the floating camera stays synchronized with the saved video during recording; the complete camera border stays inside the chosen physical screen. It remains available across virtual desktops on that screen. All three switches can also be changed while recording. macOS requests device access when recording needs it. Turning either off stops that device; Camera Off also gates camera composition immediately, even if a camera frame was already queued.

During recording, the camera has a **Clean Signal** border: 80 fine, rounded white lines that lengthen with your **microphone**. The stronger visual response makes ordinary speech more visible, with slightly longer quiet marks and speaking strokes. Silence leaves small stationary marks; Microphone Off hides the border. Mac Audio does not animate it. The same effect is included in the saved video. Camera Off removes the face and border together, and the effect adds no extra settings. Camera placement reserves room for the full expanded border at screen edges.

The countdown disappears before capture starts. The app’s own windows and controls stay out of the recording. Files use H.264 High video and AAC audio. Capture preserves Retina pixels within a 4096 × 2304-pixel envelope, rotated for portrait screens, and targets **60 fps**. A busy encoder may drop video frames while real timestamps preserve playback speed and audio alignment. Combining Microphone and Mac Audio preserves the original compressed video without a second video encode. Everything stays on your Mac.

## Permissions

macOS may request Camera, Microphone, and Screen & System Audio Recording access. If screen permission changes, quit and reopen Horus. You can review access in System Settings → Privacy & Security. Approvals follow the app's signing identity; use stable certificate signing as described above to preserve them across rebuilds.

Opening the Studio or turning Camera On while idle leaves the camera hardware off. The placement circle stays editable without a live feed. Camera starts after the countdown when recording begins and stops when recording ends; opening the Studio during recording also keeps its mini preview as a placeholder. The desktop circle stays hidden during preparation and the countdown, and disappears as soon as you stop or cancel. If the chosen screen disconnects or changes layout/resolution during capture, Horus stops and preserves the captured video. Quitting finalizes an active recording before exiting. Closing the main window keeps recording controls available during capture. The shortcut **⌘R** works while Horus is active; the floating control and menu bar work while using other apps. Horus does not register a global keyboard shortcut.

## Verify

```sh
swift test
./scripts/build-app.sh
codesign --verify --deep --strict build/Horus.app
```

Tests cover screen selection and locked targets, display disconnect/mode changes, cross-monitor camera bounds, inverse placement, screen/camera H.264 composition, mirrored camera movement, AAC mixing, audio switches, file recovery, and the visible start-sequence gate, minimum display durations and cancellation. They use synthetic media and do not open camera/microphone hardware or capture the private desktop.

Verified November 23, 2026: 62 tests passed, release build completed, and bundle signature verified for Horus 1.5.0 (6). Native inspection exercised the chooser with Built-in Retina Display and ARZOPA, selection changes, camera placement, cancel, and returning to selection after a failed start. Live studio camera preview was exercised; desktop window inspection showed no camera panel during preview/preparation. At that time, end-to-end screen/audio capture was pending local approval of Screen & System Audio Recording, and the attempt stopped at that permission check. The selected visual direction is [02 Worked](docs/design-explorations/2026-11-23-pencil-options/horus-pencil-options.png).

November 25, 2026: Horus 1.5.1 (7) introduced the corrected menu bar logo. Native template rendering verified transparent paper, an empty eye center, preserved proportions and light/dark tinting at 18 points high. Release build and bundle signature checks passed.

Horus 1.6.0 (8) updated the audio switches. All **63 tests** passed, including a new queued-audio mute test that decodes the final mixed MP4. Its release build and signature checks passed.

Horus **1.6.1 (9)** was installed with Apple Development certificate signing and its normal signing requirements. The repeated Screen & System Audio Recording approval failure was traced to macOS retaining an earlier ad-hoc build's code requirement. Stable signing and reauthorization resolved that mismatch. Actual Record/Stop sessions saved playable MP4s to Downloads; decoded PCM verified audio presence in microphone-only and Mac Audio-only recordings.

Live Mac Audio Off → On changes, both live sources together, and a recorded spoken phrase remain unverified. See [audio verification evidence and remaining checks](docs/verification/2026-11-25-audio.md).

November 28, 2026: The line after moving the camera persisted in **1.6.2 (10)** and **1.6.3 (11)**. Horus **1.6.4 (12)** replaced the moving SwiftUI surface with a native canvas, circular mask and native mouse handling. All **36 targeted native-canvas and placement tests** passed. Eight actual horizontal drags with the camera off/on showed no line, and the user confirmed the fix. See [preview verification](docs/verification/2026-11-28-preview-border.md).

Horus **1.6.5 (13)** initially locked the studio window. It preserved the normal 380 × 405-point studio content instead of restoring a compressed frame, and locked window movement/resizing. All **13 targeted window-policy and native-camera tests** passed. Installed edge/title/background drag attempts left the 380 × 433-point native frame unchanged; the camera still moved independently. See [fixed-window verification](docs/verification/2026-11-28-fixed-window.md).

Horus **1.7.2 (17)** introduced the camera switch and movable fixed-size studio. Camera, Microphone and Mac Audio start On; Camera Off records the screen and selected audio without a camera circle. All **86 regression tests** passed, followed by **15 final window-policy/native-camera tests** after the header gesture change. Actual Camera-Off and live On → Off → On sessions saved H.264/AAC MP4s; decoded video confirmed camera visibility and non-silent audio. The studio uses a native header window-drag gesture with fixed dimensions; physical-mouse movement acceptance is pending because app-local automated dragging was inconclusive. See [camera-source verification](docs/verification/2026-11-28-camera-sources.md).

Horus **1.7.3 (18)** reordered the controls to **Camera → Microphone → Mac Audio**. The release build and strict signature validation passed; native accessibility and screenshot inspection confirmed the installed row order.

Horus **1.8.0 (19)** added the visible start sequence. Record now shows **1 → 2 → 3 → START** before capture, with a full visible interval for every phase even after a delayed wake. All **90 tests** passed, including saved H.264/AAC verification of all eight source combinations. A real 217.6-second recording confirmed independent microphone/system audio, exact silence with both audio switches Off, and Camera On/Off in saved video. Microphone follows the macOS default input, which was **AirPods Max** at the post-test device inspection. See [switch and start verification](docs/verification/2026-11-28-switches-and-start.md).

Horus **1.8.1 (20)** simplified the former screen chooser to the monitor arrangement, display list and Cancel/Record buttons. It removed the duplicate lower preview while keeping camera placement in the main studio and during recording. A native two-monitor fixture render verified the compact 420 × 351-point layout, and the signed release build and installed signature checks passed.

Horus **1.9.0 (21)** replaces that chooser with the approved inline **Screen** menu above Record. It appears only with multiple monitors, initially selects Screen 1, and lists at most three numbered monitors with their real names. Record starts the existing countdown directly; the selected target stays locked while busy. All **103 regression tests** passed, and six actual native fixture layouts verified the fixed studio dimensions, complete labels, saved feedback and disabled selection. The signed release was installed as the single active copy and inspected Ready on the available one-monitor setup. See [inline monitor verification](docs/verification/2026-11-28-inline-screen-menu.md).

Horus **1.10.0 (22)** preserves Retina detail and targets **60 fps**, allowing lower actual frame rates under load while retaining real-time playback and audio alignment. Combining the two audio routes preserves the original compressed video. All **119 tests** passed. The installed app created a 2940 × 1912 screen-only MP4 measuring **59.86 fps**; synthetic Retina camera-overlay and screen-only tests measured about 60 fps. The release is installed with the same stable signature and source settings restored. See [Retina and frame-rate verification](docs/verification/2026-11-28-retina-sixty-fps.md).

Horus **1.11.0 (23)** adds the voice-reactive camera border: 40 broad black spikes, a thin quiet state and a white contrast halo. Only the microphone drives it; native previews and the saved MP4 share the same effect frame. All **148 tests** passed, including decoded video checks for voice, mute, Mac Audio isolation and Camera Off. A Retina camera-and-ring test measured about 60 fps. The stable-signed update is installed with previous source settings restored. See [reactive-ring verification](docs/verification/2026-11-28-reactive-camera-ring.md).

Horus **1.11.1 (24)** implements the selected **Clean Signal** design: 80 thin black rounded strokes replace the filled crown in previews and saved videos. All **148 tests** passed, including decoded H.264 checks for voice and source gates; the Retina camera test measured **60.15 fps**. The stable-signed update is installed with previous source settings restored. See [Clean Signal verification](docs/verification/2026-11-29-clean-signal.md).

Horus **1.11.2 (25)** doubles Clean Signal line lengths at maximum voice while preserving the quiet marks and 220-point face. Shared placement keeps the expanded border inside the selected display. All **157 tests** passed; the Retina camera test measured **60.25 fps**. The stable-signed update is installed with previous source settings restored. See [doubled Clean Signal verification](docs/verification/2026-11-29-clean-signal-double-length.md).

Horus **1.12.0 (26)** adds circular-camera resizing directly from its border, without visible handles. Drag inside to move; drag the edge to resize between 120 and 360 points, before or during recording. All **193 tests** passed, including decoded live-size H.264 checks. Actual installed Studio border/inner gestures were exercised successfully, and previous source settings restored. See [border-resize verification](docs/verification/2026-11-29-border-camera-resize.md).

Horus **1.12.1 (27)** keeps camera hardware off while arranging the Studio. Its mini preview is an editable placeholder; the camera starts after the countdown and is released at Stop before export finishes, while a retained frame preserves the MP4 tail. All **207 tests** passed. The stable-signed update is installed and its idle placeholder was exercised with Camera On. See [recording-only camera verification](docs/verification/2026-11-29-recording-only-camera.md).

Horus **1.14.1 (36)** reuses unchanged quiet ring artwork and drawing resources, skips redundant silent preview paths, and removes repeated camera-mask string formatting. The 60 fps target, Retina quality, white border and audio routing remain unchanged. All **251 regression tests** passed, including exact ring-pixel comparisons and decoded source/audio checks. Component benchmarks measure reduced rendering work; they do not establish an overall CPU, RAM or battery percentage. See [resource-efficiency verification](docs/verification/2026-11-29-resource-efficiency.md).

Technical reference: [Apple’s ScreenCaptureKit sample](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos).
