import AppKit
import SwiftUI

struct ScreenPickerView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var camera: CameraService

    private var canStart: Bool {
        model.selectedDisplay != nil && (!model.cameraEnabled || (!camera.isStarting && !model.updatingCamera)) && !model.updatingAudio
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Choose a screen")
                .font(.system(size: 14, weight: .semibold))

            ScreenArrangementView(displays: model.availableDisplays,
                selectedID: model.selectedDisplay?.id, choose: model.chooseDisplay)
                .frame(height: 110)

            ScrollView {
                VStack(spacing: 6) {
                    ForEach(Array(model.availableDisplays.enumerated()), id: \.element.id) { index, display in
                        screenRow(display, number: index + 1)
                    }
                }
            }
            .frame(height: min(144, CGFloat(model.availableDisplays.count) * 44))

            if let display = model.selectedDisplay {
                Text(model.cameraEnabled ? "Camera position" : "Screen preview")
                    .font(.system(size: 12))
                CameraPlacementView(model: model, camera: camera)
                    .aspectRatio(display.frame.width / max(1, display.frame.height), contentMode: .fit)
                    .frame(height: min(200, 376 * display.frame.height / max(1, display.frame.width)))
                    .frame(maxWidth: .infinity)
            }

            HStack(spacing: 10) {
                Button { model.cancelDisplaySelection() } label: {
                    Text("Cancel")
                        .font(.system(size: 12))
                        .frame(width: 90, height: 44)
                        .background(.white)
                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(.black, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)

                Button { model.confirmDisplaySelection() } label: {
                    Label("Record", systemImage: "record.circle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(InkSurface())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                .disabled(!canStart)
                .opacity(canStart ? 1 : 0.45)
            }
        }
        .padding(22)
        .frame(width: 420)
        .background(StudioTheme.paper)
        .foregroundStyle(StudioTheme.ink)
        .environment(\.locale, Locale(identifier: "en"))
    }

    private func screenRow(_ display: CaptureDisplay, number: Int) -> some View {
        let selected = model.selectedDisplay?.id == display.id
        return Button { model.chooseDisplay(id: display.id) } label: {
            HStack(spacing: 10) {
                Text("\(number)")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 24, height: 24)
                    .foregroundStyle(selected ? .white : .black)
                    .background {
                        if selected { InkSurface() }
                        else { Rectangle().fill(.white).overlay(Rectangle().strokeBorder(.black, lineWidth: 1)) }
                    }
                Text(display.name).font(.system(size: 12)).lineLimit(1)
                Spacer(minLength: 4)
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold))
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity).frame(height: 38)
            .contentShape(Rectangle())
            .overlay(Rectangle().strokeBorder(.black, lineWidth: selected ? 1 : 0))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Screen \(number), \(display.name)")
        .accessibilityValue(selected ? "Selected" : "Not selected")
    }
}

/// Physical arrangement disambiguates monitors that have the same name.
private struct ScreenArrangementView: View {
    let displays: [CaptureDisplay]
    let selectedID: CGDirectDisplayID?
    let choose: (CGDirectDisplayID) -> Void

    var body: some View {
        GeometryReader { geometry in
            let bounds = displays.reduce(CGRect.null) { $0.union($1.frame) }
            let scale = min(max(0, geometry.size.width - 16) / max(1, bounds.width),
                            max(0, geometry.size.height - 16) / max(1, bounds.height))
            let left = (geometry.size.width - bounds.width * scale) / 2
            let top = (geometry.size.height - bounds.height * scale) / 2

            ForEach(Array(displays.enumerated()), id: \.element.id) { index, display in
                let selected = display.id == selectedID
                Button { choose(display.id) } label: {
                    Text("\(index + 1)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(selected ? .white : .black)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if selected { InkSurface() }
                            else { Rectangle().fill(.white).overlay(Rectangle().strokeBorder(.black, lineWidth: 1)) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(width: max(2, display.frame.width * scale - 4),
                       height: max(2, display.frame.height * scale - 4))
                .position(x: left + (display.frame.midX - bounds.minX) * scale,
                          y: top + (bounds.maxY - display.frame.midY) * scale)
                .accessibilityLabel("Screen \(index + 1), \(display.name)")
                .accessibilityValue(selected ? "Selected" : "Not selected")
            }
        }
    }
}
