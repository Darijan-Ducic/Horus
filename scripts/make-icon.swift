import AppKit
import Foundation

let destination = CommandLine.arguments[1]
let iconset = URL(fileURLWithPath: destination).appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func render(size: Int) -> Data {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let scale = CGFloat(size) / 1024
    let transform = NSAffineTransform()
    transform.scale(by: scale)
    transform.concat()
    let outer = NSBezierPath(roundedRect: NSRect(x: 45, y: 45, width: 934, height: 934), xRadius: 218, yRadius: 218)
    NSColor(calibratedRed: 0.97, green: 0.94, blue: 0.86, alpha: 1).setFill()
    outer.fill()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.17)
    shadow.shadowBlurRadius = 30
    shadow.shadowOffset = NSSize(width: 0, height: -18)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor(calibratedRed: 0.91, green: 0.32, blue: 0.16, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 170, y: 300, width: 684, height: 464), xRadius: 132, yRadius: 132).fill()
    NSGraphicsContext.restoreGraphicsState()
    NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.16, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 374, y: 221, width: 276, height: 62), xRadius: 31, yRadius: 31).fill()
    NSBezierPath(roundedRect: NSRect(x: 481, y: 263, width: 62, height: 68), xRadius: 12, yRadius: 12).fill()
    NSBezierPath(ovalIn: NSRect(x: 365, y: 390, width: 294, height: 294)).fill()
    NSColor(calibratedRed: 0.98, green: 0.93, blue: 0.79, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 415, y: 440, width: 194, height: 194)).fill()
    NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.16, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 459, y: 484, width: 106, height: 106)).fill()
    NSColor.white.withAlphaComponent(0.9).setFill()
    NSBezierPath(ovalIn: NSRect(x: 474, y: 550, width: 25, height: 25)).fill()
    NSColor(calibratedRed: 1, green: 0.79, blue: 0.55, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 745, y: 662, width: 30, height: 30)).fill()
    image.unlockFocus()
    let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
    return bitmap.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    try render(size: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try render(size: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
