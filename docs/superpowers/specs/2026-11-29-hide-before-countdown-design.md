# Hide Studio before the recording countdown

Record must hide Studio immediately, then show the existing 1 → 2 → 3 → START overlay on the locked recording screen, then start camera and screen capture. This is the sequence explicitly requested by the user. Source settings, countdown visuals and durations are unchanged.

After validation and setting `preparing`, AppModel orders the existing Studio window out synchronously before scheduling its startup Task. It preserves the window instead of closing or animating it into the Dock. Hide and show share the same identifier/title lookup. Remove the late miniaturization after capture starts.

Existing failure and cancellation paths restore Studio, as does Stop. Missing or already hidden Studio is safe for menu-bar recording. Startup defer must not reopen Studio during app termination. A user who explicitly reopens Studio during startup will not have it hidden again by a stale completion.

Verify native visibility before any asynchronous startup work, preservation of frame/content/window controls, cancellation before device access, and existing full countdown/camera-order tests. Build with the established signer and update the installed app.
