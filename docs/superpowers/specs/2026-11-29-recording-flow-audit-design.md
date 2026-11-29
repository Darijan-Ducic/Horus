# Recording flow: prepared capture, live voice and stable Studio

## Camera startup

The countdown previously overlapped camera startup but ended before display discovery, writer setup, stream startup and preview attachment. Prepare camera frames and ScreenCaptureKit concurrently with the full 1 → 2 → 3 → START sequence. Bind/size the camera preview while hidden; entering `.starting` must not detach that prepared session. Wait for actual camera and complete screen buffers. Only then perform a synchronous commit: hide the countdown, begin the writer, mark recording active and present the already prepared camera. If preparation is slow, retain START. No video or audio is encoded during preparation.

Prepared cancellation stops the stream and cancels the writer instead of attempting to finish a movie with no frames. Preserve run identifiers, cancellation checks after every suspension, late-error guards and prompt camera cleanup.

## Voice response

Keep raw capture timestamps for ordering microphone packets, but use their effective monotonic visual time for the ring freshness deadline. Otherwise packets arriving behind an already advanced video clock can remain stale forever. Microphone Off, Camera Off and Stop retain their synchronized visibility gates; white strokes and independent Mac Audio remain unchanged. Validate real microphone input, appended levels, decoded AAC and visible/recorded ring activity. Synthetic tests alone do not establish that a physical microphone delivered speech.

The system's selected microphone remains the source; inventory identifies AirPods Max with an authorized, unmuted input. A temporary direct-input comparison is diagnostic only and must not ship or remain active after Microphone Off.

## Stable settings layout

Reserve a fixed 20-point footer slot in Studio regardless of saved URL. Populate actions only when a recording exists, and constrain the header to one line. Saving/clearing a recording must not change the camera placement canvas, control positions or native window size; Record/Stop/Saving update within the same button footprint.
