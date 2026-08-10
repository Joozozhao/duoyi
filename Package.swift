// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Duoyi",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "Duoyi", targets: ["Duoyi"])
    ],
    targets: [
        .executableTarget(
            name: "Duoyi",
            path: "Sources/Duoyi",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Translation")
            ]
        )
    ]
)
