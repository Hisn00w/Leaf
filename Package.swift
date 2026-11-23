// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Leaf",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Leaf", targets: ["Leaf"])
    ],
    targets: [
        .target(
            name: "HardwareSensors",
            path: "Sources/HardwareSensors",
            publicHeadersPath: "include",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "Leaf",
            dependencies: ["HardwareSensors"],
            path: "Sources/Leaf",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .testTarget(
            name: "LeafTests",
            dependencies: ["Leaf"],
            path: "Tests/LeafTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
