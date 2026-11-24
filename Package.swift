// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Horus",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "Horus", targets: ["Horus"])],
    targets: [
        .executableTarget(name: "Horus", path: "Sources/Webcam"),
        .testTarget(name: "HorusTests", dependencies: ["Horus"], path: "Tests/WebcamTests")
    ],
    swiftLanguageModes: [.v5]
)
