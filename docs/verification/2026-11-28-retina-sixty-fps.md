# Retina and 60 FPS — Horus 1.10.0 (22)

Verified November 28, 2026.

## Resolution and encoder quality

ScreenCaptureKit now uses `contentRect × pointPixelScale`, with real display-mode pixels as fallback. This fixes the current Retina mode recording at 1470 × 956 instead of **2940 × 1912**. AppModel also validates display changes against real mode pixels.

VideoRecordingQuality shares the **60 FPS** target across capture, composition and encoder hints. It preserves proportions, uses even dimensions and fits a rotating **4096 × 2304** envelope for larger screens. H.264 High MP4 remains the format; the requested bitrate scales with pixels/cadence within 12–100 Mbps, giving this laptop a 56,212,800-bit/second budget. This is not a constant file-size guarantee. Screen-only native-size buffers bypass the full-frame Core Image copy; camera composition keeps its GPU path. Frame reordering is disabled for realtime performance.

## Drops and final-frame timing

Actual host-clock presentation timestamps preserve playback speed and audio alignment when encoder readiness causes skipped frames. A forced 400 ms gap is retained in saved video.

Testing found `endSession` alone could leave the final video track at 0.057 seconds while audio/asset duration covered about 0.45 seconds. Finalization now drains one image at the requested stop time, verifies the append and retries declined renders to a bounded deadline. A three-second timeout preserves the captured movie with a warning. The regression forces three declined final renders, then checks exactly one final image, video duration and an audible AAC tail. A proposed six-buffer cap was removed after review found a possible encoder-retention deadlock.

## Audio mix without video recompression

MixedAudioExporter first mixes the audio-only composition to AAC, then remuxes the original compressed video with passthrough. Original media remains recoverable until success; scratch files are cleaned on success, failure or cancellation. Unsupported trailing empty composition ranges are not used.

A nominal-60-FPS synthetic source with skipped deadlines, two delayed audio routes, a transform and a 0.3-second video tail verifies **all 100 compressed H.264 payloads, every PTS and sample duration are identical** after mixing. Dimensions, transform and total duration remain identical; one AAC track contains both routes at the correct times. A destination-collision test preserves source/existing files. Valid zero-byte reader edit/end markers are distinguished from encoded frames.

## Regression and local performance

The final `swift test` run passed **119 tests, 0 failures**, in **55.404 seconds**, including existing source switches, camera, audio, countdown, monitor/window checks and the new policy/export/drop tests. Whitespace checks passed. Final independent review found no remaining actionable defects.

| Generated 2940 × 1912 pipeline | Decoded FPS | Maximum PTS gap |
| --- | ---: | ---: |
| Camera overlay | 60.35 | 0.0233 s |
| Screen only | 60.50 | 0.0183 s |

These short local synthetic measurements do not guarantee a minimum FPS on other computers or workloads. Generated PCM was encoded and inspected, never played; automated tests opened no capture devices.

## Installed app and actual recording

Release build: **11.02 seconds**. Both built and installed bundles passed deep, strict signature validation with the unchanged Apple Development identity/designated requirement. No privacy approval was reset. The previous idle app was quit normally; exact-manifest replacement moved the new bundle to `/Applications/Horus.app` and recoverably trashed the replaced bundle. Spotlight returned only this active path and no build/Horus.app remained.

The installed **1.10.0 (22)** app completed an actual screen-only Record → countdown → saved MP4 session with all three sources Off. The resulting file has **2940 × 1912 pixels, 1064 frames over 17.767 seconds, 59.859 measured FPS**, nominal 59.887 FPS and maximum PTS gap 0.070 seconds. Its zero audio tracks match the disabled audio sources. No new permission dialog appeared. The local proof file remains in Downloads; it was not uploaded or played.

Native UI returned Ready, with the Screen selector hidden for one physical display. Prior **Camera Off / Microphone On / Mac Audio On** settings were restored and verified.

## Evidence and scope

- `/tmp/horus-1.10.0-final-tests.log`
- `/tmp/horus-1.10.0-media-tests.log`
- `/tmp/horus-1.10.0-build.log`
- `/tmp/horus-1.10.0-installed-recording.json`
- `/Users/darijan/Downloads/Horus 2026-11-28 21.03.53 7698.mp4`

TinyFish was used only for an initial documentation lookup, then excluded at the user's request. Subsequent work stayed local; no external service, integration or dependency was added to Horus. No Git remote is configured; verified changes are committed locally.
