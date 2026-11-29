# Voice-reactive camera ring

Horus gains an irregular monochrome radial border around its circular webcam. The user confirmed that **only microphone/voice audio** drives the animation. After seeing the first preview, the user requested larger, more visible black spikes: the final direction uses 40 broad, solid black teeth and a fuller connected base, with a white contrast halo. Silence keeps a thin calm border. The effect is present in both native previews and the saved MP4, without new interface controls.

Keep the existing 220-point face and normalized placement APIs. Reserve at most 22 points outside the face for the complete ring; expand only the transparent floating panel and translate its frame back to face coordinates before clamping or publishing movement. The Studio uses persistent native layers alongside the existing circular mask, preserving its drag-line fix.

Read existing gain-adjusted microphone PCM without altering it. A queue-owned envelope maps speech level to a smoothed animation with quick attack and slower release, silence/stale gating and immediate mute behavior. The compositor derives one immutable level/time frame from its real host timestamp, publishes it through a small locked box, and uses the same frame for saved drawing. Native previews poll the box at up to 30Hz without broad SwiftUI updates. No additional microphone session, audio output, network dependency or playback is introduced.

Shared deterministic geometry drives native shape layers and a small reusable camera-sized bitmap for Core Image composition. Retain Retina detail and the 60-FPS target. Camera Off or an unavailable camera frame suppresses all camera effects; microphone Off leaves the calm border. Mac Audio never activates it.

Verification includes the visual preview, PCM format/immutability tests, deterministic envelope and mute/stale behavior, geometry bounds, native dragging/clamping/layer lifecycle, final-MP4 ring visibility/reactivity/Camera-Off behavior and local Retina performance. Build and install 1.11.0 (23) with the existing signature, restore source settings and preserve a single active copy.
