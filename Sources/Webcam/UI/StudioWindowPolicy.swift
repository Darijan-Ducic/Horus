import AppKit
import SwiftUI

@MainActor
enum StudioWindowPolicy {
    static let contentSize = NSSize(width: 380, height: 405)

    static func studioWindow(in windows: [NSWindow]) -> NSWindow? {
        windows.first { $0.identifier?.rawValue == "studio" }
            ?? windows.first { $0.title == "Horus" }
    }

    static func hideStudio(in windows: [NSWindow]) {
        // Preserve the scene and its settings without waiting for a Dock animation.
        studioWindow(in: windows)?.orderOut(nil)
    }

    /// SwiftUI owns the content size; this policy only limits window interactions.
    static func apply(to window: NSWindow) {
        window.isMovable = true
        window.isMovableByWindowBackground = true
        window.styleMask.remove(.resizable)
        window.standardWindowButton(.zoomButton)?.isEnabled = false

        var behavior = window.collectionBehavior
        behavior.remove([.fullScreenPrimary, .fullScreenAuxiliary, .fullScreenAllowsTiling])
        behavior.insert([.fullScreenNone, .fullScreenDisallowsTiling])
        window.collectionBehavior = behavior
    }
}

/// Configures only the studio window containing this invisible background view.
struct StudioWindowConfiguration: NSViewRepresentable {
    func makeNSView(context: Context) -> ConfigurationView { ConfigurationView(frame: .zero) }

    func updateNSView(_ view: ConfigurationView, context: Context) { view.configureWindow() }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ConfigurationView, context: Context) -> CGSize? {
        .zero
    }

    final class ConfigurationView: NSView {
        private var reapplicationScheduled = false

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            setAccessibilityElement(false)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override var intrinsicContentSize: NSSize { .zero }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configureWindow()
        }

        func configureWindow() {
            guard let window else { return }
            StudioWindowPolicy.apply(to: window)
            guard !reapplicationScheduled else { return }
            reapplicationScheduled = true

            // SwiftUI may finish its own window setup later in this run-loop turn.
            // Resolve the current window then, without retaining a detached window.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.reapplicationScheduled = false
                guard let window = self.window else { return }
                StudioWindowPolicy.apply(to: window)
            }
        }
    }
}
