import AppKit

enum HorusBrand {
    static let logo: NSImage? = {
        guard let url = Bundle.main.url(forResource: "HorusLogo", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()
}
