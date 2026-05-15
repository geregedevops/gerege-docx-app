// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GeregeDocX",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "GeregeDocX", targets: ["GeregeDocX"]),
    ],
    targets: [
        .executableTarget(
            name: "GeregeDocX",
            path: "Sources/GeregeDocX",
            exclude: ["Info.plist"]
        ),
    ]
)
