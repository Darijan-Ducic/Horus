# Camera hardware only for recording

The user wants to arrange Horus without a live webcam feed or the camera-use indicator. The Studio keeps an editable placeholder circle for position and diameter; it never attaches the live capture session, including when opened during a recording. The desktop recording bubble and saved MP4 continue to show the live camera.

Camera On while idle is a next-recording preference. It must not request permission, configure an input, or start the session. Record prepares permissions, runs the full 1 → 2 → 3 → START sequence, hides the countdown, then starts the camera and recording. Live Camera On during an existing recording may start the session; stale enable completions after Off, Stop, failure or quit are rejected.

Stop first pauses the compositor on its serial queue and retains the camera buffer needed for final-frame draining. It then releases camera hardware before stream shutdown, video completion or audio mixing. Final saved frames still use the retained buffer and respect Camera Off. Cancel, failed startup, unexpected capture termination and shutdown also release the session. Returning to Studio cannot restart it. The Camera On preference is retained after Stop.

Position/diameter controls, selected-display bounds, circular mask, Clean Signal microphone response, independent audio gates, fixed Studio size and current recording quality remain unchanged. Tests must verify idle preferences without device access, countdown ordering and cancellation, Studio session detachment, and decoded H.264 tails after the live camera buffer is cleared. Native acceptance checks Camera On at rest with an editable placeholder and no live feed.
