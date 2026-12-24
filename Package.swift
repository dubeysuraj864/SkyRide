// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "SkyRide",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "SkyRide", targets: ["SkyRide"])
    ],
    targets: [
        .executableTarget(
            name: "SkyRide",
            path: "Sources/SkyRide",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Speech"),
                .linkedFramework("Carbon"),
                .linkedFramework("ApplicationServices")
            ]
        )
    ]
)
