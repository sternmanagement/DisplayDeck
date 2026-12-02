// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DisplayDeck",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "VirtualDisplayBridge", linkerSettings: [.linkedFramework("CoreGraphics")]),
        .executableTarget(
            name: "DisplayDeck",
            dependencies: ["VirtualDisplayBridge"],
            swiftSettings: [.unsafeFlags(["-swift-version", "5"])],
            linkerSettings: [.linkedFramework("Carbon"), .linkedFramework("ScreenCaptureKit")]
        ),
    ]
)
