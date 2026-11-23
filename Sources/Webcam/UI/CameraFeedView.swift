import SwiftUI
import AVFoundation

/// The demonstration uses the same layout and panel without starting camera hardware.
struct CameraFeedView: View {
    let session: AVCaptureSession
    let isDemo: Bool

    var body: some View {
        if isDemo { DemoPortraitView() }
        else { CameraPreview(session: session) }
    }
}
