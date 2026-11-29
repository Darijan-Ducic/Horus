# Recording flow audit — Horus 1.13.1 (31)

## Stable Studio

The native hosted regression reproduced camera-canvas resizing from **268×174 to 231×150** when a saved URL inserted the footer, then the reverse shift when Record cleared it. The fixed 20-point footer slot makes all three states use the same geometry; actions exist only when there is a saved recording. The native geometry test now passes, with fixed window/content size and no device access.

## Prepared camera and screen capture

The old countdown gate hid START before asynchronous ScreenCaptureKit discovery, writer setup, stream startup and preview attachment. Capture is now prepared concurrently with camera/countdown. Preparation receives screen data without encoding, waits for actual first camera/screen buffers, and keeps the prepared preview hidden. After all preparation and full countdown, a synchronous commit begins recording and orders the prepared camera window front. Cancelling preparation stops the stream and cancels its unwritten movie.

Native trace run44C54672 measured countdown order-out at uptime1428182.901834, recording commit1428182.902001, writer begin1428182.902049, and camera order-front1428182.903925. The removed serial setup gap is **2.1ms between window-order calls**; these calls do not measure first displayed pixels. Camera and capture preparation completed before the final START hold ended.

## Voice

Added delayed-packet regressions at 200/350/500ms and 30/60fps. They reproduced 466 assertion failures with the old freshness clock. Raw capture time now orders packets; effective monotonic visual time controls freshness. All 15 effect-state tests pass.

Early real clips decoded to digital silence. The system-selected AirPods Max input was authorized, connected, unmuted and at 90% volume, and CoreAudio/AVFoundation selected the same device. This did not establish a device-selection defect. A confirmed spoken comparison probe using the existing ScreenCaptureKit writer path then measured raw RMS **.061625**, appended RMS **.064624**, and ring levels varying **0–.762358**. The saved **28.57s H.264/AAC2940×1912** clip decoded to RMS **−36.25dBFS**, peak **−10.41dBFS**, proving nonzero recorded voice-level audio. No playback or speech-recognition/intelligibility claim was used.

The separate direct microphone comparison service and all trace hooks were removed before the final build. Private evidence remains only under `/tmp/horus-flow-probes`, `/tmp/horus-flow-native-trace.jsonl`, and `/tmp/horus-flow-spoken-proof.json`. A final spoken acceptance on the build without comparison capture is pending user availability.

An independent inspection of decoded frames from that spoken probe also confirmed encoded white-ring movement. A fixed rightmost spoke within the native 600×600 camera crop measured 2 contiguous neutral-white pixels in the first frame, 6 at 21.75s, 28 at 26.833s and 8 at 28.5s. Private camera-only crops visually confirm short marks, extended strokes and shortened strokes; the camera is present in the first and near-final sampled frames. The first frame has no countdown overlay. Evidence and measurement limits: `/tmp/horus-flow-ring-proof/encoded-ring-inspection.json`. This establishes the comparison run's encoded response, not final no-comparison microphone acceptance.

## Checks and installation

- Focused startup/writer/layout/effect checks: **34 tests, 0 failures**, **2.320s**.
- Full suite after cleanup: **232 tests, 0 failures**, **92.160s**, including first-screen waiter resolution/cancellation, no pre-commit output, prepared cancellation, all preparation completion orders and delayed packets.
- Synthetic Retina overlay **59.25fps**, screen only **60.10fps**, maximum PTS gaps **.0383s/.0183s**; these are workload-specific observations.
- Final signed release build passed in **19.02s**. Installed `/Applications/Horus.app` is **1.13.1 (31)**, exact build manifest, same designated signer, strict signature verification passed; replaced copy is recoverable in Trash. Receipt `/tmp/horus-1.13.1-installed.json`.
- Final native app opens Ready with all three sources On and the stable compact layout. Independent startup review found no further material lifetime issue after the temporary microphone comparison was removed.
- Final source review also rechecked cancellation, prepared-writer gating, first-frame readiness, camera presentation and live source toggles; no actionable findings. It cannot establish physical microphone delivery without the remaining spoken acceptance.

Implementation checkpoints are local commits `0ab437c` (stable Studio), `b8e7f09` (delayed microphone envelope) and `7164105` (prepared capture startup and release version). No remote is configured, and nothing was pushed.

Logs: `/tmp/horus-flow-red.log`, `/tmp/horus-flow-model-layout.log`, `/tmp/horus-flow-focused.log`, `/tmp/horus-1.13.1-tests.log`, `/tmp/horus-1.13.1-build.log`.
