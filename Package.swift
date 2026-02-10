// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "rtxvg",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "rtxvg",
            resources: [
                .process("rtxvg.metal"),
                .copy("default.metallib"),
            ]
        ),
    ]
)
