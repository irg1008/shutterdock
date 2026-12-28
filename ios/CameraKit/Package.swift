// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CameraKit",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [.library(name: "CameraKit", targets: ["CameraKit"])],
    targets: [
        .target(name: "CameraKit"),
        .testTarget(name: "CameraKitTests", dependencies: ["CameraKit"]),
    ]
)
