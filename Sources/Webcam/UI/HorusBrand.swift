import AppKit

enum HorusBrand {
    static let logo: NSImage? = {
        guard let url = Bundle.main.url(forResource: "HorusLogo", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()

    static let menuBarLogo: NSImage? = logo.flatMap(makeMenuBarLogo)

    /// macOS tints a template's alpha mask; the white paper in the original mark
    /// must be transparent rather than becoming a solid menu bar rectangle.
    static func makeMenuBarLogo(from image: NSImage) -> NSImage? {
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: source.width, height: source.height,
                  bitsPerComponent: 8, bytesPerRow: source.width * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var minX = source.width, minY = source.height, maxX = -1, maxY = -1
        for y in 0..<source.height {
            for x in 0..<source.width {
                let offset = y * context.bytesPerRow + x * 4
                let luminance = (54 * Int(pixels[offset]) + 183 * Int(pixels[offset + 1])
                    + 19 * Int(pixels[offset + 2]) + 128) >> 8
                // Channels are premultiplied, so alpha - luminance also handles
                // transparent source pixels without giving them a black fringe.
                let alpha = UInt8(max(0, Int(pixels[offset + 3]) - luminance))
                pixels[offset] = 0
                pixels[offset + 1] = 0
                pixels[offset + 2] = 0
                pixels[offset + 3] = alpha
                if alpha > 8 {
                    minX = min(minX, x); minY = min(minY, y)
                    maxX = max(maxX, x); maxY = max(maxY, y)
                }
            }
        }
        guard maxX >= minX, maxY >= minY, let mask = context.makeImage() else { return nil }
        let bounds = CGRect(x: max(0, minX - 2), y: max(0, minY - 2),
                            width: min(source.width - 1, maxX + 2) - max(0, minX - 2) + 1,
                            height: min(source.height - 1, maxY + 2) - max(0, minY - 2) + 1)
        guard let cropped = mask.cropping(to: bounds) else { return nil }
        let size = NSSize(width: 18 * CGFloat(cropped.width) / CGFloat(cropped.height), height: 18)
        let template = NSImage(cgImage: cropped, size: size)
        template.isTemplate = true
        return template
    }
}
