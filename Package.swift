// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "UltrawideLockWidgets",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "UltrawideLockWidgets", targets: ["UltrawideLockWidgets"])
    ],
    targets: [
        .target(
            name: "UltrawideStudioKit",
            path: "Sources/UltrawideLockWidgets",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreImage"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("Network"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("Carbon"),
                .linkedFramework("Security"),
                .linkedFramework("LocalAuthentication"),
                .linkedFramework("OpenDirectory"),
                .linkedFramework("EventKit"),
                .linkedFramework("WebKit")
            ]
        ),
        .executableTarget(
            name: "UltrawideLockWidgets",
            dependencies: ["UltrawideStudioKit"],
            path: "Sources/AppEntry"
        ),
        .testTarget(
            name: "UltrawideLockWidgetsTests",
            dependencies: ["UltrawideStudioKit"],
            path: "Tests/UltrawideLockWidgetsTests"
        )
    ]
)
