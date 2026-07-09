// swift-tools-version: 6.1

import PackageDescription

let package = Package(
    name: "OrchardNoir",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "OrchardNoir", targets: ["OrchardNoir"])
    ],
    targets: [
        .executableTarget(
            name: "OrchardNoir",
            path: "Sources/OrchardNoir"
        )
    ]
)
