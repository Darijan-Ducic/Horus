# Keep the recording camera visible above other applications

Camera On must show the draggable circular camera on the selected desktop while recording, including when Studio is hidden and another application is active. The saved MP4 already contains the camera correctly; this correction concerns native overlay windows.

The shared overlay panel factory currently declares Space and fullscreen behavior but no role for joining other applications' window sets. Add AppKit's `.canJoinAllApplications` role to the camera and recording-controls panels, preserving their existing level, nonactivating style and Space/fullscreen flags. This role is documented for floating windows and system overlays in the installed SDK's `NSWindow.h`. No app activation is needed to keep the camera visible.

Expose the existing factory internally as a static method so device-free tests exercise the actual creation path. Verify the role and existing panel configuration, then verify a real desktop camera while Horus is inactive. Retain the existing stop cleanup, circular geometry, drag/resize limits and movie composition.
