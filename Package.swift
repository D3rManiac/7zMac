// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "7zMac",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SevenZipMac", targets: ["SevenZipMac"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        // UI-free core: locating 7zz, running it, parsing its output.
        .target(name: "SevenZipKit", path: "Sources/SevenZipKit"),
        // The SwiftUI/AppKit application.
        .executableTarget(
            name: "SevenZipMac",
            dependencies: [
                "SevenZipKit",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "Sources/SevenZipMac",
            // Sparkle.framework is copied to Contents/Frameworks by scripts/build-app.sh.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(
            name: "SevenZipKitTests",
            dependencies: ["SevenZipKit"],
            path: "Tests/SevenZipKitTests"
        ),
    ]
)
