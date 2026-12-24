// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MacLoad",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .target(
            name: "MacLoadCore",
            path: "Sources/MacLoadCore"
        ),
        .executableTarget(
            name: "MacLoad",
            dependencies: ["MacLoadCore"],
            path: "Sources/MacLoad",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "MacLoadCoreTests",
            dependencies: ["MacLoadCore"],
            path: "Tests/MacLoadCoreTests"
        )
    ]
)
