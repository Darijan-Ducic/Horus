# Horus

Record your screen, your voice and your Mac’s sound in one video.

Horus is a native macOS screen recorder with an optional circular camera you can move and resize. Use it for product demos, walkthroughs, lessons or quick updates. When you stop, your recording is saved as an **MP4 in Downloads**.

## Why Horus?

- **Screen, face and audio together.** Explain what you are showing while your audience can see you.
- **Three simple switches.** Include only the camera and audio you need.
- **A camera that moves with you.** Reposition or resize your circle before or during recording.
- **A border that follows your voice.** Fine white lines respond to your microphone and appear in the saved video.
- **Clear video.** Retina detail with a 60 fps target; the actual frame rate may be lower under load.
- **Local recording.** Media is processed on your Mac. No account or upload is needed to record.

## How to record

1. Open **Horus**. Camera, Microphone and Mac Audio start **On**.
2. If multiple monitors are connected, choose a **Screen**. The menu shows up to three screens with their numbers and monitor names. With one monitor, Horus selects it automatically.
3. Set the three switches and arrange your camera circle in the preview.
4. Click **Record**, or press **⌘R** while Horus is active. The main window hides and a large **3 → 2 → 1 → START** countdown appears. The camera prepares during startup; the live circle appears when recording begins.
5. Finish with **Stop**, the Horus menu bar controls, or **⌘R** after bringing Horus to the front.
6. Find your MP4 in **Downloads**. To see the saved recording in Horus, choose **Open Horus** from its menu bar icon.

The countdown and Horus controls stay out of your video. The selected screen stays fixed for that recording.

## Choose what goes into your video

| Control | On | Off |
|---|---|---|
| **Camera** | Add your face in a movable circle. | Record without the camera circle. |
| **Microphone** | Record your voice. | Leave your microphone out of the recording. |
| **Mac Audio** | Record sound from apps on your Mac. | Leave computer sound out of the recording. |

You can change these switches while recording. For a silent screen recording, turn both audio switches Off.

Horus uses your default camera and the microphone selected in macOS. To speak through a headset, select its microphone as your Mac’s input before recording.

## Move and resize your camera

Drag **inside the circle** to move it. Drag **the border** inward or outward to make it smaller or larger. It always stays circular and within the selected screen, including when you switch virtual desktops on that screen.

The idle preview is a positioning placeholder, so opening Horus does not activate the camera. The camera warms up during recording startup and switches off when you stop or cancel.

The white border reacts only to **your microphone**, not Mac Audio. Turning Microphone Off hides the border; turning Camera Off removes the circle and border together.

## Start and stop from the keyboard

**Press Command + R (⌘R) while Horus is the active app.**

| Current state | What ⌘R does |
|---|---|
| Ready | Start a recording with the current settings. |
| Preparing or counting down | Cancel startup. No video is saved. |
| Recording | Stop and save the video to Downloads. |
| Saving | No action while the video saves. |

**To stop from the keyboard, bring Horus to the front and press ⌘R.** This shortcut belongs to Horus: in your browser, ⌘R continues to reload the page normally. While another app is active, you can also use the floating **Stop** control or Horus’s menu bar icon.

## macOS permissions

Horus requires **macOS 15 or later**. macOS requests **Screen & System Audio Recording** access, plus Camera and Microphone access when recording needs those sources.

Manage these under **System Settings → Privacy & Security**. If you change screen-recording permission, quit and reopen Horus before trying again.

## Build from source

You need **Xcode 16 or later** with its command-line tools.

```sh
git clone https://github.com/Darijan-Ducic/Horus.git
cd Horus
./scripts/build-app.sh
```

Move `build/Horus.app` into **Applications**, then open it. Keep one installed copy so it is clear which version you are using.

The build script signs the app with an available Apple signing identity, or uses ad-hoc signing if none is available. With multiple identities, choose one explicitly:

```sh
HORUS_CODE_SIGN_IDENTITY="<certificate name or SHA-1>" ./scripts/build-app.sh
```

Use the same signing identity across rebuilds to help preserve macOS privacy approvals.

## Development

Open `Package.swift` in Xcode, or run:

```sh
swift test
```

Tests use generated video and audio; they do not open capture devices. See the [verification notes](docs/verification) for recording, audio, camera and performance checks.
