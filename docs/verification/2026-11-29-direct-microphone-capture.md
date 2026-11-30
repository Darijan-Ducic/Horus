# Direct headphone microphone capture — Horus1.13.4(34)

## Reproduction and correction

Installed1.13.3 recorded exact digital-zero AAC in confirmed spoken test5B2D with Camera/Microphone On and Mac Audio Off. Core Audio and AVFoundation selected the same authorized, connected, unmuted AirPods Max input. This reproduced the microphone acquisition failure independently of the ring styling.

Microphone now has one AVFoundation capture owner, emitting stable48kHz mono Float32 PCM. ScreenCaptureKit records only the screen and Mac Audio. Direct buffers pass through the existing serial writer/gain/meter/mixing path, with generation rejection for stale queued PCM across Off→On. Construction/idle never opens microphone hardware. Failed live enable rolls back; Stop/cancellation releases the microphone before writer finalization; committed runtime failures preserve captured video and report the interruption.

Startup waits for the first valid converted microphone PCM packet, including silence, with a cancellable10-second no-samples deadline. Capture timestamps are converted from the session synchronization clock into the writer's host clock using CMSyncConvertTime; payload and duration are retained, and callback arrival time is never substituted. AVFoundation output timing belongs to the session clock. [Apple synchronizationClock documentation](https://developer.apple.com/documentation/avfoundation/avcapturesession/synchronizationclock).

An intermediate direct trial7774 had nonzero audio but its AAC began55.86seconds into a63.20-second movie. Final readiness and clock conversion address the startup/timing boundary; three deterministic clock fixtures cover+55seconds,−30seconds and host-clock identity. The intermediate trial is not acceptance evidence.

## Verification

-9hardware-free microphone lifecycle cases: idle construction, permission denial, cancellation before/during start, stale success, idempotency, startup failure without fatal runtime notification, runtime failure and stale post-stop failure.
- Decoded AAC/ring regression: pre-mute queued loud PCM cannot reappear after Off→On, even when an envelope reset would visually conceal a leaked packet.
- Focused final service/clock checks:12tests,0failures,4.034seconds.
- Final complete suite: **246tests,0failures**,253.512seconds. Synthetic Retina overlay60.10fps and screen-only60.45fps; maximum PTS gaps0.0217/0.0183seconds.
- Final signed release build succeeded (Swift production build87.58seconds). Exact installed manifest, same designated signer and strict signature validation passed. Receipt `/tmp/horus-1.13.4-installed-final.json`.
- Native final app is1.13.4(34), Ready with Camera/Microphone/Mac Audio On. No monitoring, audible tones, playback or diagnostic microphone client is involved.

## Real headphone acceptance

Final BD64 is46.20seconds of2940×1912 H.264 plus AAC. Camera/Microphone were On and Mac Audio Off. Decoded audio RMS is−38.91dBFS, peak−11.61dBFS. AAC starts14.646milliseconds after video and ends34.896milliseconds before it. An additional native start5F1A begins AAC18.979milliseconds after video, confirming another aligned start.

Encoded BD64 camera is present in the first and exact final frames. The same white spoke changes approximately3pixels at rest→32/39/30pixels across three measured audio-energy peaks→3pixels at the end. The user independently confirmed the live border moves while speaking. Private proof is `/tmp/horus-final-voice-proof/inspection.json`; no voice recordings or camera crops are tracked in Git.

This verifies real input→saved nonzero AAC→reactive encoded ring on the final sole-microphone capture path. PCM measurements and sparse frames establish coarse correspondence and track alignment, not spoken-word recognition or exact lip synchronization. The interactive BD64 trial averaged about28.17video frames/second on the working laptop; the60fps target remains adaptive under machine load and is not claimed as a fixed physical rate. Source switching also has decoded automated coverage; no destructive device-unplug or permission-reset test was forced.

Logs: `/tmp/horus-1.13.4-tests-final.log`, `/tmp/horus-1.13.4-timing-focused.log`, `/tmp/horus-1.13.4-build-final.log`.
