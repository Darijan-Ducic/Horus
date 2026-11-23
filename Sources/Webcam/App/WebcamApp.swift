import SwiftUI
import AppKit

@main
struct WebcamApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Webcam", id: "studio") {
            StudioView(model: model, camera: model.camera, engine: model.engine)
                .onAppear { delegate.model = model }
                .preferredColorScheme(.light)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Recording") {
                Button(model.isBusy ? "Stop Recording" : "Start Recording") {
                    model.toggleRecording()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model.engine.state == .stopping)
            }
        }

        MenuBarExtra {
            Button("Open Webcam") { model.showStudio() }
            Divider()
            Button(model.isBusy ? "Stop Recording" : "Start Recording") {
                model.toggleRecording()
            }
            .disabled(model.engine.state == .stopping)
            Button("Open Downloads") { model.openDownloads() }
            Divider()
            Button("Quit Webcam") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: model.engine.state == .recording ? "record.circle.fill" : "web.camera")
        }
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
