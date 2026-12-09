// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "7zMac",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SevenZipMac", targets: ["SevenZipMac"]),
    ],
    targets: [
        // UI-free core: locating 7zz, running it, parsing its output.
        .target(name: "SevenZipKit", path: "Sources/SevenZipKit"),
        // The SwiftUI/AppKit application.
        .executableTarget(
            name: "SevenZipMac",
            dependencies: ["SevenZipKit"],
            path: "Sources/SevenZipMac"
        ),
        .testTarget(
            name: "SevenZipKitTests",
            dependencies: ["SevenZipKit"],
            path: "Tests/SevenZipKitTests"
        ),
    ]
)
