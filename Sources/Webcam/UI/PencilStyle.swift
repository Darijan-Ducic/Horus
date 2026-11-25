import SwiftUI
import CoreGraphics

/// A cached, deterministic graphite fill. Callers supply the shape so the same
/// material can be used for a button, switch, toolbar, or countdown surface.
struct PencilFill: View {
    var body: some View {
        Color.black.overlay {
            Image(decorative: PencilTexture.image, scale: PencilTexture.scale)
                .resizable(resizingMode: .tile)
                .interpolation(.high)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// The small squared corners and ink edge shared by filled Horus controls.
struct InkSurface: View {
    var cornerRadius: CGFloat = 2

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        PencilFill()
            .clipShape(shape)
            .overlay(shape.strokeBorder(.black, lineWidth: 1))
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

struct PencilSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        PencilSwitch(configuration: configuration)
    }
}

private struct PencilSwitch: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool

    var body: some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 14) {
                configuration.label
                    .frame(maxWidth: .infinity, alignment: .leading)
                track
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .focusEffectDisabled()
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
        }
    }

    private var track: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(.white)
            InkSurface().opacity(configuration.isOn ? 1 : 0)
            RoundedRectangle(cornerRadius: 2)
                .strokeBorder(.black, lineWidth: 1)
            Text("On")
                .foregroundStyle(.white)
                .frame(width: 38)
                .opacity(configuration.isOn ? 1 : 0)
            Text("Off")
                .foregroundStyle(.black)
                .frame(width: 38)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .opacity(configuration.isOn ? 0 : 1)
            RoundedRectangle(cornerRadius: 1)
                .fill(.white)
                .overlay { InkSurface(cornerRadius: 1).opacity(configuration.isOn ? 0 : 1) }
                .overlay(RoundedRectangle(cornerRadius: 1).strokeBorder(.black, lineWidth: 1))
                .frame(width: 22, height: 22)
                .offset(x: configuration.isOn ? 42 : 4)
        }
        .font(.system(size: 11, weight: .semibold))
        .frame(width: 68, height: 30)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: configuration.isOn)
        .overlay {
            if isFocused {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(.black, lineWidth: 1.5)
                    .padding(-4)
            }
        }
        .accessibilityHidden(true)
    }
}

private enum PencilTexture {
    static let scale: CGFloat = 2

    // Draw once at Retina resolution. A fixed seed keeps the pores and pencil
    // strokes stable through layout, hover, recording, and countdown updates.
    static let image: CGImage = {
        let size = CGSize(width: 192, height: 128)
        let context = CGContext(data: nil,
            width: Int(size.width * scale), height: Int(size.height * scale),
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(CGColor(gray: 0.035, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        context.setLineCap(.round)

        var random = PencilRandom(seed: 0x484F525553)
        for _ in 0..<2_000 {
            let x = random.next() * size.width
            let y = random.next() * size.height
            let length = 0.8 + random.next() * 6.5
            let rise = length * (0.24 + random.next() * 0.22)
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.025 + random.next() * 0.13))
            context.setLineWidth(0.2 + random.next() * 0.45)
            // Wrap strokes across the tile edges to avoid a visible seam.
            for offset in [CGPoint.zero, CGPoint(x: -size.width, y: 0), CGPoint(x: 0, y: size.height), CGPoint(x: -size.width, y: size.height)] {
                context.move(to: CGPoint(x: x + offset.x, y: y + offset.y))
                context.addLine(to: CGPoint(x: x + length + offset.x, y: y - rise + offset.y))
                context.strokePath()
            }
        }
        // Sparse dry marks carry the visible Worked grain; the finer strokes
        // above keep the dark areas from becoming flat between those marks.
        for _ in 0..<170 {
            let x = random.next() * size.width
            let y = random.next() * size.height
            let length = 2 + random.next() * 3.5
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.17 + random.next() * 0.23))
            context.setLineWidth(0.35 + random.next() * 0.65)
            for offset in [CGPoint.zero, CGPoint(x: -size.width, y: 0), CGPoint(x: 0, y: size.height), CGPoint(x: -size.width, y: size.height)] {
                context.move(to: CGPoint(x: x + offset.x, y: y + offset.y))
                context.addLine(to: CGPoint(x: x + length + offset.x, y: y - length * 0.32 + offset.y))
                context.strokePath()
            }
        }
        for _ in 0..<750 {
            let x = random.next() * size.width
            let y = random.next() * size.height
            let width = 0.45 + random.next() * 1.4
            let height = 0.35 + random.next() * 0.85
            context.setFillColor(CGColor(gray: 1, alpha: 0.2 + random.next() * 0.45))
            for offset in [CGPoint.zero, CGPoint(x: -size.width, y: 0), CGPoint(x: 0, y: -size.height), CGPoint(x: -size.width, y: -size.height)] {
                context.fillEllipse(in: CGRect(x: x + offset.x, y: y + offset.y, width: width, height: height))
            }
        }
        return context.makeImage()!
    }()
}

private struct PencilRandom {
    var seed: UInt64

    mutating func next() -> CGFloat {
        seed = 2_862_933_555_777_941_757 &* seed &+ 3_037_000_493
        return CGFloat(seed >> 32) / CGFloat(UInt32.max)
    }
}
