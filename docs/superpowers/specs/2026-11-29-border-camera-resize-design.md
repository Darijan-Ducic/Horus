# Circular camera border resizing

The user chooses resizing by dragging the circular face edge, with no visible handle or controls. Dragging slightly inside continues to move the camera. Both gestures work in the Studio preview and during recording on the selected physical screen.

The camera diameter starts at220points and is adjustable between120and360points; displays too small for that preference proportionally fit the complete camera and animated border. The camera always remains circular and the existing Clean Signal artwork scales with it. The fixed Studio window is unaffected. Diameter is a same-session preference, consistent with current source settings; no persistence or additional configuration is introduced.

A five-point invisible edge band on the full-size camera (three UIpoints in the scaled Studio preview, capped on tiny faces) selects resize. The inner disk selects move. The cursor supplies directional feedback at the border. The selected mode is latched at mouse-down, so crossing the border later cannot switch gestures.

A resize uses the initial pointer/frame throughout. Project the pointer delta along its original radial direction; twice that projected distance changes the diameter. Preserve the initial face center unless fitting the complete artwork on the selected display requires translation. Clamping at either diameter/display limit must remain reversible. Camera Off, disabled interaction, view teardown or display/layout changes cancel the gesture; its own resize model updates must not cancel it.

The model owns requested diameter and normalized anchor. Every accepted resize updates Studio, native panel and the existing recorder rectangle explicitly. The native view uses global pointer coordinates so changing panel origin/size cannot introduce drift. The preview maps pointer/frame coordinates back to the selected physical display. Existing audio, microphone-driven envelope, frame rate and camera mirroring are unchanged. There is no resize control to composite into saved video.

Verification covers edge versus inner hit tests, outward/inward/tangential drags, min/max reversal, invalid/tiny display geometry, callback/lifecycle cancellation, model and native/preview synchronization, plus decoded H.264 frames at multiple camera sizes. No test playback or hardware capture is needed for these checks.
