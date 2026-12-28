// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Magix2Safety",
    platforms: [
        .iOS(.v17),
        .macOS(.v13)
    ],
    products: [
        .library(name: "Magix2Safety", targets: ["Magix2Safety"])
    ],
    targets: [
        .target(
            name: "Magix2Safety",
            path: "Sources/Magix2Safety"
        ),
        .testTarget(
            name: "Magix2SafetyTests",
            dependencies: ["Magix2Safety"],
            path: "Tests/Magix2SafetyTests"
        )
    ]
)
