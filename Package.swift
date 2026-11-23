// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Webcam",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "Webcam", targets: ["Webcam"])],
    targets: [
        .executableTarget(name: "Webcam", path: "Sources/Webcam"),
        .testTarget(name: "WebcamTests", dependencies: ["Webcam"])
    ],
    swiftLanguageModes: [.v5]
)
