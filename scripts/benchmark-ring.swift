// Synthetic component benchmark: no capture devices, desktop recording or audio playback.
// Compile/run with scripts/benchmark-resources.sh. Figures are not whole-app consumption.
import AppKit
import CoreGraphics
import CoreImage
import CoreVideo
import Darwin
import Foundation

@main struct RingBenchmark {
    static func main() throws {
        let mode = CommandLine.arguments.dropFirst().first ?? "quiet"
        let face = CGRect(x: 1700, y: 100, width: 440, height: 440)
        let renderer = CameraRingRenderer()
        let preview = AudioReactiveRingLayer()
        preview.configure(around: CGRect(x: 45, y: 45, width: 220, height: 220), contentsScale: 2)
        let previewMode = mode.hasPrefix("preview-")
        let gpu = CIContext(options: [.cacheIntermediates: false])
        let bounds = CGRect(x: 0, y: 0, width: 700, height: 700)
        var target: CVPixelBuffer?
        precondition(CVPixelBufferCreate(kCFAllocatorDefault, 700, 700, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &target) == kCVReturnSuccess)
        let buffer = target!
        let count = previewMode ? 6_000 : 600
        func draw(_ i: Int) {
            autoreleasepool {
                let level = mode.hasSuffix("quiet") ? 0.0 : 0.5 + 0.4 * sin(Double(i) * 0.03)
                if previewMode {
                    preview.update(frame: CameraEffectFrame(level: level, hostTime: 500 + Double(i) / 60))
                    return
                }
                let image = renderer.image(around: face, frame: CameraEffectFrame(level: level, hostTime: 500 + Double(i) / 60))!
                gpu.render(image.transformed(by: CGAffineTransform(translationX: -1550, y: 0)),
                           to: buffer, bounds: bounds, colorSpace: CGColorSpaceCreateDeviceRGB())
            }
        }
        // Real sessions begin quiet before the first spoken frame.
        if mode == "speaking", let quiet = renderer.image(around: face, frame: .quiet) {
            gpu.render(quiet.transformed(by: CGAffineTransform(translationX: -1550, y: 0)),
                       to: buffer, bounds: bounds, colorSpace: CGColorSpaceCreateDeviceRGB())
        }
        if previewMode { preview.update(frame: .quiet) }
        for i in 0..<30 { draw(i) }
        var before = rusage(), after = rusage()
        getrusage(RUSAGE_SELF, &before)
        let start = ContinuousClock.now
        for i in 0..<count { draw(i) }
        let duration = start.duration(to: .now)
        getrusage(RUSAGE_SELF, &after)
        func cpu(_ u: rusage) -> Double {
            Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1_000_000
        }
        print("mode=\(mode) frames=\(count) wall=\(duration) cpu_seconds=\(cpu(after)-cpu(before)) peak_rss=\(after.ru_maxrss)")
    }
}
