# Visible recording start

The requested screen overlay reads **1 → 2 → 3 → START**. Each numeral is shown for one second; START is shown for half a second. The total gate is 3.5 seconds after permission preparation and screen selection. The current monochrome pencil card is retained, with smaller type for START so it fits.

Use typed phases shared by the monotonic scheduler, overlay, studio status and floating controls. Each phase uses a monotonic deadline at least its duration after presentation. Late wake-ups extend the sequence rather than skipping a number or START. Cancellation and timing errors fail closed at every phase. The overlay is hidden before ScreenCaptureKit or the movie writer starts; countdown and START frames are not encoded.

The user explicitly requested this sequence. No extra settings or confirmation step is added. Camera, Microphone and Mac Audio keep their independent bindings and initial On values.

Verification combines controlled-clock phase and cancellation tests, an eight-combination encoded-video/audio matrix, and native installed-app recordings with a known system tone. The physical microphone is checked separately from fixture audio: nonzero PCM alone does not establish intelligible human speech.
