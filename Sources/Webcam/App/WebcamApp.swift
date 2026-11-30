import SwiftUI
import AppKit

@main
struct HorusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Horus", id: "studio") {
            StudioView(model: model, camera: model.camera, engine: model.engine)
                .onAppear { delegate.model = model }
                .preferredColorScheme(.light)
                .windowResizeBehavior(.disabled)
                .windowFullScreenBehavior(.disabled)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultSize(width: StudioWindowPolicy.contentSize.width, height: StudioWindowPolicy.contentSize.height)
        .defaultPosition(.center)
        .windowBackgroundDragBehavior(.enabled)
        .restorationBehavior(.disabled)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Recording") {
                Button(recordingCommandTitle) {
                    if let event = NSApp.currentEvent, event.type == .keyDown, event.isARepeat { return }
                    model.toggleRecording()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.engine.state == .stopping)
            }
        }

        MenuBarExtra {
            Button("Open Horus") { model.showStudio() }
            Divider()
            Button(recordingCommandTitle) {
                model.toggleRecording()
            }
            .disabled(model.engine.state == .stopping)
            Button("Open Downloads") { model.openDownloads() }
            Divider()
            Button("Quit Horus") { NSApp.terminate(nil) }
        } label: {
            HStack(spacing: 3) {
                if let logo = HorusBrand.menuBarLogo {
                    Image(nsImage: logo).renderingMode(.template)
                } else {
                    Text("H").font(.system(size: 14, weight: .semibold))
                }
                if model.engine.state == .recording {
                    Image(systemName: "circle.fill").font(.system(size: 5))
                }
            }
            .accessibilityLabel(model.engine.state == .recording ? "Horus, recording" : "Horus")
            .help(model.engine.state == .recording ? "Horus — Recording" : "Horus")
        }
    }

    private var recordingCommandTitle: String {
        if model.preparing { return "Cancel Recording" }
        return model.isBusy ? "Stop Recording" : "Start Recording"
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        model?.showStudio()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.isBusy else {
            model?.shutdown()
            return .terminateNow
        }
        Task {
            await model.finishForTermination()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
