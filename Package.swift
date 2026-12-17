// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Leaf",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Leaf", targets: ["Leaf"])
    ],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.9.6")],
    targets: [
        .target(
            name: "HardwareSensors",
            path: "Sources/HardwareSensors",
            publicHeadersPath: "include",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "Leaf",
            dependencies: ["HardwareSensors", .product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Leaf",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.linkedFramework("IOKit"), .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(
            name: "LeafTests",
            dependencies: ["Leaf"],
            path: "Tests/LeafTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
