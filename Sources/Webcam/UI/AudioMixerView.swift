import SwiftUI

struct AudioMixerView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            channel("Microfono", icon: "mic", enabled: $model.microphoneEnabled, gain: $model.microphoneGain)
            channel("Audio del Mac", icon: "speaker.wave.2", enabled: $model.systemAudioEnabled, gain: $model.systemGain)
            Text("0% muto · 100% originale · 200% amplificato")
                .font(.system(size: 8)).foregroundStyle(StudioTheme.muted)
            Text("Regola i volumi anche mentre registri.")
                .font(.system(size: 9, weight: .medium)).foregroundStyle(StudioTheme.orange)
        }
    }

    private func channel(_ name: String, icon: String, enabled: Binding<Bool>, gain: Binding<Double>) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 12)).frame(width: 15)
                Text(name).font(.system(size: 12, weight: .medium))
                Spacer()
                Text(enabled.wrappedValue ? "\(Int((gain.wrappedValue * 100).rounded()))%" : "Off")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(enabled.wrappedValue ? StudioTheme.ink : StudioTheme.muted)
                    .accessibilityLabel("Volume \(name): \(Int((gain.wrappedValue * 100).rounded())) percento")
                Toggle("Includi \(name)", isOn: enabled)
                    .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                    .disabled(model.isBusy)
            }
            HStack(spacing: 8) {
                Image(systemName: "speaker.slash").font(.system(size: 8)).foregroundStyle(StudioTheme.muted)
                Slider(value: gain, in: 0...2)
                    .controlSize(.small)
                    .accessibilityLabel("Volume \(name)")
                    .accessibilityValue("\(Int((gain.wrappedValue * 100).rounded())) percento")
                    .disabled(!enabled.wrappedValue || !model.canAdjustMix)
                Image(systemName: "speaker.wave.3").font(.system(size: 8)).foregroundStyle(StudioTheme.muted)
            }
        }
    }
}
