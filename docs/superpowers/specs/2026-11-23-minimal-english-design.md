# Minimal English Webcam

The user’s latest request supersedes the previous interface. Show a compact native window containing Webcam, a plain placement surface with the real circular camera (or a camera permission button), two switches named Microphone and Mac Audio, and Record/Stop. No marketing copy, slide illustration, avatar, demo mode, volume sliders, display/device menus, appearance controls or size presets.

Camera shape is always a circle with fixed220pt desktop diameter. Dragging it in the placement preview updates the same normalized travel anchor used by the actual floating panel and recorded compositor. Dragging the real face panel updates the preview in return. Both paths stay active while recording and clamp to the captured display. SwiftUI top-left coordinates are converted to AppKit bottom-left coordinates explicitly.

Audio switches remain available during capture. The engine prepares both audio inputs and outputs, requests microphone permission only when enabled, and updates ScreenCaptureKit capture flags when toggled. Disabled streams are gated immediately; later enable restores the source without adding AVAssetWriter inputs after recording started. The floating recording control shows time and Stop, with access to the minimal controls window.

Record starts the real camera if needed, counts down, captures the default display and saves one MP4 in Downloads. Camera permission/start failure is actionable. Product strings, menu commands, errors and usage descriptions are English; operating-system-owned localization follows macOS. Saving completion offers Open/Show in Finder. Preview and controls remain excluded from screen capture.

Verify anchor round-trips, negative display origins, y direction and clamping, existing encoded composition/audio tests, live source toggles, English source strings, release bundle/signature and native UI. QA must not turn on camera or record private desktop content; use the empty circular permission placeholder. Close task-owned windows after inspection.
