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
            CommandMenu("Registrazione") {
                Button(model.isBusy ? "Interrompi registrazione" : "Avvia registrazione") {
                    model.toggleRecording()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model.engine.state == .stopping)
            }
        }

        MenuBarExtra {
            Button("Apri Webcam") { model.showStudio() }
            Divider()
            Button(model.isBusy ? "Interrompi registrazione" : "Avvia registrazione") {
                model.toggleRecording()
            }
            .disabled(model.engine.state == .stopping)
            Button("Apri Download") { model.openDownloads() }
            Divider()
            Button("Esci da Webcam") { NSApp.terminate(nil) }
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
