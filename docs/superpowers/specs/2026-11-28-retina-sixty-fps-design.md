# Retina recording at up to 60 FPS

The user selected higher video quality and a target of 60 FPS, with lower actual frame rates acceptable on a busy or slower laptop. This authorizes updating the existing native app and installed copy without introducing new UI choices.

Capture full Retina pixel detail using the display content filter's point-to-pixel scale. Preserve the current laptop's 2940 × 1912 pixels instead of recording 1470 × 956. Larger sources fit a rotating 4096 × 2304 envelope, never upscaling, with even encoder dimensions. Keep H.264 High MP4 compatibility and raise the requested bitrate according to pixel count and 60 FPS, bounded between 12 and 100 Mbps.

One shared policy supplies capture interval, compositor interval, expected encoder rate and frame duration. Use real host-clock presentation timestamps and skip frames when the encoder is unavailable; do not generate a fictitious constant frame count or speed the timeline up. Preserve requested stop time if the final video frame is skipped. Native-size screen-only buffers can pass directly to the encoder, while the camera keeps its existing GPU composition.

Combining the microphone and Mac Audio must not recompress video. Export the audio-only mix, then remux that audio with the original compressed video using passthrough. Preserve timestamps, dimensions and source recovery on failure. Maintain independent source switches and the existing countdown, monitor menu, camera movement and permission identity.

Verify pure sizing/bitrate policy, saved high-resolution H.264, real-time timestamp gaps under forced frame drops, stop duration, compressed video payload preservation across audio mixing and decoded audio. Measure synthetic Retina throughput for screen-only and camera-overlay cases without a machine-sensitive pass/fail floor. Never open camera/microphone hardware or play calibration sounds for automated tests. Run the regression suite, review, build and install 1.10.0 (22) using stable signing and a single active app copy.

Apple references: [ScreenCaptureKit sample](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos), [content filter properties](https://developer.apple.com/documentation/screencapturekit/sccontentfilter).
