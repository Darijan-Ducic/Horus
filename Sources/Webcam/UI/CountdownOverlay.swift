import AppKit
import SwiftUI

/// A separate click-through panel keeps the countdown visible while the user arranges other apps.
@MainActor
final class CountdownOverlay {
    private var panel: NSPanel?

    func show(number: Int, on displayFrame: CGRect) {
        let size = CGSize(width: 270, height: 270)
        if panel == nil {
            let panel = CountdownPanel(contentRect: .zero,
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.title = "Recording countdown"
            panel.level = .statusBar
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            panel.hidesOnDeactivate = false
            panel.ignoresMouseEvents = true
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            self.panel = panel
        }
        panel?.contentView = NSHostingView(rootView: CountdownCard(number: number))
        panel?.setFrame(CGRect(x: displayFrame.midX - size.width / 2,
                              y: displayFrame.midY - size.height / 2,
                              width: size.width, height: size.height), display: true)
        panel?.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }
    func close() { panel?.close(); panel = nil }
}

private final class CountdownPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct CountdownCard: View {
    let number: Int

    var body: some View {
        Text("\(number)")
            .font(.system(size: 200, weight: .semibold, design: .default))
            .monospacedDigit()
            .foregroundStyle(.white)
            .frame(width: 270, height: 270)
            .background(PencilFill())
            .overlay(Rectangle().strokeBorder(.white.opacity(0.85), lineWidth: 1))
            .accessibilityLabel("Recording starts in \(number) seconds")
    }
}
