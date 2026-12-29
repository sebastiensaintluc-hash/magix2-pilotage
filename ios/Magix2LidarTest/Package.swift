// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Magix2Lidar",
    platforms: [
        .iOS(.v17),
        .macOS(.v13)
    ],
    products: [
        .library(name: "Magix2Safety", targets: ["Magix2Safety"]),
        .library(name: "Magix2Perception", targets: ["Magix2Perception"]),
        .library(name: "Magix2World", targets: ["Magix2World"]),
        .library(name: "Magix2Planning", targets: ["Magix2Planning"]),
        .library(name: "Magix2Recording", targets: ["Magix2Recording"])
    ],
    targets: [
        .target(
            name: "Magix2Safety",
            path: "Sources/Magix2Safety"
        ),
        .target(
            name: "Magix2Perception",
            dependencies: ["Magix2Safety"],
            path: "Sources/Magix2Perception"
        ),
        .target(
            name: "Magix2World",
            dependencies: ["Magix2Perception"],
            path: "Sources/Magix2World"
        ),
        .target(
            name: "Magix2Planning",
            dependencies: ["Magix2Perception"],
            path: "Sources/Magix2Planning"
        ),
        .target(
            name: "Magix2Recording",
            dependencies: ["Magix2Safety", "Magix2Perception"],
            path: "Sources/Magix2Recording"
        ),
        .testTarget(
            name: "Magix2SafetyTests",
            dependencies: ["Magix2Safety"],
            path: "Tests/Magix2SafetyTests"
        ),
        .testTarget(
            name: "Magix2PerceptionTests",
            dependencies: ["Magix2Perception", "Magix2Safety"],
            path: "Tests/Magix2PerceptionTests"
        ),
        .testTarget(
            name: "Magix2WorldTests",
            dependencies: ["Magix2World"],
            path: "Tests/Magix2WorldTests"
        ),
        .testTarget(
            name: "Magix2PlanningTests",
            dependencies: ["Magix2Planning", "Magix2Perception"],
            path: "Tests/Magix2PlanningTests"
        ),
        .testTarget(
            name: "Magix2RecordingTests",
            dependencies: ["Magix2Recording"],
            path: "Tests/Magix2RecordingTests"
        )
    ]
)
