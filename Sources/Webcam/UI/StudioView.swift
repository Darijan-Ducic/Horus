import SwiftUI
import AppKit

enum StudioTheme {
    static let paper = Color(red: 0.97, green: 0.96, blue: 0.93)
    static let ink = Color(red: 0.15, green: 0.17, blue: 0.16)
    static let muted = Color(red: 0.43, green: 0.45, blue: 0.42)
    static let orange = Color(red: 0.91, green: 0.32, blue: 0.16)
    static let line = Color(red: 0.87, green: 0.87, blue: 0.83)
}

struct StudioView: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var model: AppModel
    @ObservedObject var camera: CameraService
    @ObservedObject var engine: RecordingEngine

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 20) {
                    title
                    stage
                    HStack(spacing: 8) {
                        Image(systemName: "hand.draw").font(.system(size: 13))
                        Text("La tua faccia, dove vuoi tu. Trascina la webcam sul desktop.")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(StudioTheme.muted)
                    if let url = model.savedURL { savedCard(url) }
                    else { workflow }
                }
                .frame(width: 490)
                settings.frame(width: 268)
            }
            .padding(.horizontal, 32).padding(.top, 26).padding(.bottom, 24)
            Divider().overlay(StudioTheme.line)
            footer
        }
        .frame(width: 854)
        .background(StudioTheme.paper)
        .foregroundStyle(StudioTheme.ink)
        .tint(StudioTheme.orange)
        .onAppear {
            model.reopenStudio = { openWindow(id: "studio") }
            model.refreshDevices()
        }
        .alert("Webcam ha bisogno di attenzione", isPresented: Binding(
            get: { model.errorMessage != nil || engine.errorMessage != nil || camera.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil; engine.errorMessage = nil; camera.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { model.errorMessage = nil; engine.errorMessage = nil; camera.errorMessage = nil }
            Button("Impostazioni Privacy") { model.openPrivacy("") }
        } message: {
            Text(model.errorMessage ?? engine.errorMessage ?? camera.errorMessage ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "web.camera.fill")
                .font(.system(size: 20, weight: .semibold)).foregroundStyle(StudioTheme.orange)
            Text("webcam").font(.system(size: 23, weight: .bold, design: .rounded)).tracking(-1)
            Text("IL TUO PICCOLO STUDIO")
                .font(.system(size: 8, weight: .bold, design: .monospaced)).tracking(1.4)
                .foregroundStyle(StudioTheme.muted).padding(.leading, 12)
            Spacer()
            HStack(spacing: 6) {
                Circle().fill(engine.state == .recording ? StudioTheme.orange : Color(red: 0.31, green: 0.48, blue: 0.36))
                    .frame(width: 6, height: 6)
                Text(model.statusText).font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.white.opacity(0.65), in: Capsule())
        }
        .padding(.horizontal, 32).padding(.top, 33).padding(.bottom, 21)
        .overlay(alignment: .bottom) { Rectangle().fill(StudioTheme.line).frame(height: 1) }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Un’idea. Un clic.\nCi sei anche tu.")
                .font(.system(size: 34, weight: .medium, design: .serif)).tracking(-1.25)
                .lineSpacing(-2)
                .fixedSize(horizontal: false, vertical: true)
            Text("Registra lo schermo. Mettici la faccia.")
                .font(.system(size: 12)).foregroundStyle(StudioTheme.muted)
        }
    }

    private var stage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18).fill(Color(red: 0.84, green: 0.87, blue: 0.80))
            GeometryReader { geometry in
                Path { path in
                    let step: CGFloat = 24
                    for x in stride(from: CGFloat(0), through: geometry.size.width, by: step) {
                        path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: geometry.size.height))
                    }
                    for y in stride(from: CGFloat(0), through: geometry.size.height, by: step) {
                        path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: geometry.size.width, y: y))
                    }
                }.stroke(.white.opacity(0.18), lineWidth: 0.5)
            }
            VStack(spacing: 11) {
                HStack(spacing: 4) {
                    ForEach(0..<3) { _ in Circle().fill(StudioTheme.ink.opacity(0.17)).frame(width: 5, height: 5) }
                    Spacer()
                    Text("IL TUO SCHERMO").font(.system(size: 7, weight: .bold, design: .monospaced)).tracking(1.4)
                        .foregroundStyle(StudioTheme.muted)
                    Spacer().frame(width: 20)
                }
                Rectangle().fill(StudioTheme.line.opacity(0.5)).frame(height: 1)
                HStack {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: "sparkle").font(.system(size: 20, weight: .light)).foregroundStyle(StudioTheme.orange)
                        Text("Fai vedere\ncome si fa.")
                            .font(.system(size: 24, weight: .medium, design: .serif)).tracking(-0.8)
                            .fixedSize(horizontal: false, vertical: true)
                        RoundedRectangle(cornerRadius: 2).fill(StudioTheme.ink.opacity(0.1)).frame(width: 124, height: 4)
                        RoundedRectangle(cornerRadius: 2).fill(StudioTheme.ink.opacity(0.07)).frame(width: 83, height: 4)
                    }
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.bottom, 5)
            }
            .padding(16).frame(width: 340, height: 193)
            .background(StudioTheme.paper, in: RoundedRectangle(cornerRadius: 9))
            .rotationEffect(.degrees(-3))
            .shadow(color: .black.opacity(0.08), radius: 16, x: 0, y: 8)
            .offset(x: -24, y: -2)

            VStack {
                HStack {
                    Text("ANTEPRIMA COMPOSIZIONE")
                        .font(.system(size: 7, weight: .bold, design: .monospaced)).tracking(1.2)
                        .foregroundStyle(StudioTheme.ink.opacity(0.55))
                    Spacer()
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 10))
                        .foregroundStyle(StudioTheme.ink.opacity(0.4))
                }
                Spacer()
                HStack {
                    HStack(spacing: 5) {
                        Circle().fill(StudioTheme.orange).frame(width: 5, height: 5)
                        Text(engine.state == .recording ? formatDuration(engine.elapsed) : "SCHERMO + TE")
                            .font(.system(size: 8, weight: .medium, design: .monospaced)).tracking(0.6)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(StudioTheme.paper.opacity(0.9), in: Capsule())
                    Spacer()
                    cameraTile
                }
            }.padding(16)
            if let count = model.countdown {
                Text("\(count)").font(.system(size: 70, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(StudioTheme.ink.opacity(0.65))
            }
        }
        .frame(height: 266).clipShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Schema del video: lo schermo con la webcam sovrapposta")
    }

    private var cameraTile: some View {
        ZStack {
            if camera.isRunning {
                CameraPreview(session: camera.session)
            } else {
                Color(red: 0.25, green: 0.30, blue: 0.25)
                VStack(spacing: 7) {
                    Image(systemName: model.cameraEnabled ? "person.crop.rectangle" : "video.slash")
                        .font(.system(size: 24, weight: .ultraLight))
                    Text(model.cameraEnabled ? "QUI CI SEI TU" : "SOLO SCHERMO")
                        .font(.system(size: 6, weight: .semibold, design: .monospaced)).tracking(1)
                }.foregroundStyle(Color.white.opacity(0.85))
            }
        }
        .frame(width: 122, height: model.cameraShape == .circle ? 122 : 100)
        .clipShape(RoundedRectangle(cornerRadius: model.cameraShape == .circle ? 1000 : 15))
        .overlay { RoundedRectangle(cornerRadius: model.cameraShape == .circle ? 1000 : 15).strokeBorder(.white.opacity(0.8), lineWidth: 2) }
        .shadow(color: .black.opacity(0.18), radius: 9, y: 4)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel("01", "INQUADRATURA")
            VStack(alignment: .leading, spacing: 8) {
                Label("Schermo da registrare", systemImage: "display").font(.system(size: 12, weight: .medium))
                Picker("Schermo", selection: $model.selectedDisplayID) {
                    ForEach(model.displays) { Text($0.name).tag($0.id) }
                }
                .labelsHidden().pickerStyle(.menu).controlSize(.large)
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("Intero schermo · max 2560 px · 30 fps")
                    .font(.system(size: 9)).foregroundStyle(StudioTheme.muted)
            }.padding(.top, 15)
            separator
            sectionLabel("02", "LA TUA WEBCAM")
            Toggle(isOn: Binding(get: { model.cameraEnabled }, set: { model.setCameraEnabled($0) })) {
                Label("Mostra la tua faccia", systemImage: "video").font(.system(size: 12, weight: .medium))
            }.toggleStyle(.switch).controlSize(.small).padding(.top, 15)
            if model.cameraEnabled {
                Picker("Fotocamera", selection: $model.selectedCameraID) {
                    if model.cameras.isEmpty { Text("Nessuna fotocamera").tag("") }
                    ForEach(model.cameras) { Text($0.name).tag($0.id) }
                }
                .labelsHidden().pickerStyle(.menu).controlSize(.small).padding(.top, 9)
                .disabled(camera.isStarting)
                .onChange(of: model.selectedCameraID) { _, _ in model.changeCamera() }
                HStack(spacing: 9) {
                    Picker("Forma webcam", selection: $model.cameraShape) {
                        Image(systemName: "rectangle").accessibilityLabel("Rettangolo arrotondato").tag(CameraShape.rounded)
                        Image(systemName: "circle").accessibilityLabel("Cerchio").tag(CameraShape.circle)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 89)
                    Picker("Dimensione webcam", selection: $model.cameraSize) {
                        ForEach(CameraSize.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden()
                }.padding(.top, 9)
                Button { camera.isRunning ? model.showCameraOverlay() : model.activateCamera() } label: {
                    Label(camera.isStarting ? "Attivazione…" : camera.isRunning ? "Mostra webcam sul desktop" : "Attiva anteprima", systemImage: "arrow.up.right.square")
                        .font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(.plain).foregroundStyle(StudioTheme.orange)
                .padding(.top, 12).disabled(camera.isStarting)
            }
            separator
            sectionLabel("03", "AUDIO")
            Toggle(isOn: $model.microphoneEnabled) {
                Label("Microfono", systemImage: model.microphoneEnabled ? "mic" : "mic.slash")
                    .font(.system(size: 12, weight: .medium))
            }.toggleStyle(.switch).controlSize(.small).padding(.top, 15)
            Toggle(isOn: $model.systemAudioEnabled) {
                Label("Audio del Mac", systemImage: "speaker.wave.2").font(.system(size: 12, weight: .medium))
            }.toggleStyle(.switch).controlSize(.small).padding(.top, 10)
            Text("Usa le cuffie per evitare l’eco.")
                .font(.system(size: 9)).foregroundStyle(StudioTheme.muted).padding(.top, 9)
        }
        .padding(20)
        .background(.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(StudioTheme.line.opacity(0.7), lineWidth: 1) }
        .disabled(model.isBusy)
    }

    private var workflow: some View {
        HStack(alignment: .top, spacing: 20) {
            workflowStep("1", "Scegli e posiziona", "Schermo e webcam, a modo tuo.")
            workflowStep("2", "Premi Registra", "Tre secondi. Poi tocca a te.")
            workflowStep("3", "È già in Download", "Un MP4, pronto da condividere.")
        }.padding(.top, 5)
    }

    private func workflowStep(_ number: String, _ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(number).font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(StudioTheme.orange)
            Text(title).font(.system(size: 10, weight: .semibold))
            Text(subtitle).font(.system(size: 9)).foregroundStyle(StudioTheme.muted).lineLimit(2)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func savedCard(_ url: URL) -> some View {
        HStack(spacing: 11) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(red: 0.31, green: 0.48, blue: 0.36))
                .font(.system(size: 23))
            VStack(alignment: .leading, spacing: 4) {
                Text("Fatto. Il tuo video è in Download.").font(.system(size: 12, weight: .semibold))
                Text(url.lastPathComponent).font(.system(size: 9)).foregroundStyle(StudioTheme.muted).lineLimit(1)
            }
            Spacer()
            Button("Apri") { NSWorkspace.shared.open(url) }.controlSize(.small)
            Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                Image(systemName: "folder")
            }.help("Mostra nel Finder").controlSize(.small)
        }.padding(13).background(.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
    }

    private var footer: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "folder").font(.system(size: 11))
                    Text("Salvataggio automatico in Download").font(.system(size: 11, weight: .medium))
                }
                Text("Tutto sul tuo Mac. Nessun upload.").font(.system(size: 9)).foregroundStyle(StudioTheme.muted)
            }
            Spacer()
            if model.isBusy && engine.state != .stopping {
                Text(model.countdown == nil ? formatDuration(engine.elapsed) : "\(model.countdown!)")
                    .font(.system(size: 15, weight: .medium, design: .monospaced))
                    .padding(.trailing, 8)
            }
            Button { model.toggleRecording() } label: {
                HStack(spacing: 10) {
                    if engine.state == .stopping { ProgressView().controlSize(.small).colorScheme(.dark) }
                    else { Image(systemName: model.isBusy ? "stop.fill" : "record.circle").font(.system(size: 17)) }
                    Text(engine.state == .stopping ? "Salvataggio…" : model.countdown != nil ? "Annulla" : model.isBusy ? "Termina registrazione" : "Registra")
                        .font(.system(size: 13, weight: .semibold))
                    if !model.isBusy {
                        Text("⇧⌘R").font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                    }
                }
                .foregroundStyle(.white).padding(.horizontal, 21).frame(height: 46)
                .background(model.isBusy ? StudioTheme.orange : StudioTheme.ink, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(engine.state == .stopping || model.displays.isEmpty || (camera.isStarting && !model.isBusy))
            .keyboardShortcut("r", modifiers: [.command, .shift])
        }.padding(.horizontal, 32).padding(.vertical, 20)
    }

    private func sectionLabel(_ number: String, _ label: String) -> some View {
        HStack(spacing: 7) {
            Text(number).foregroundStyle(StudioTheme.orange)
            Text(label).foregroundStyle(StudioTheme.muted).tracking(1.3)
        }.font(.system(size: 8, weight: .semibold, design: .monospaced))
    }
    private var separator: some View { Rectangle().fill(StudioTheme.line).frame(height: 1).padding(.vertical, 19) }
}
