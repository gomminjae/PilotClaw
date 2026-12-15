// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "PilotClawIOS",
    products: [
        .library(name: "SwiftUI", targets: ["SwiftUI"]),
        .library(name: "UIKit", targets: ["UIKit"])
    ],
    dependencies: [
        .package(
            url: "https://github.com/codelynx/SwiftOpenUI.git",
            revision: "be517e1c1b5a4e296ac1446ccfe319fe983b5ffe"
        )
    ],
    targets: [
        .systemLibrary(name: "PilotClawLayoutABI"),
        .target(name: "PilotClawRuntime"),
        .target(name: "SwiftUI", dependencies: ["PilotClawRuntime", .product(name: "SwiftOpenUI", package: "SwiftOpenUI")]),
        .target(name: "UIKit", dependencies: ["PilotClawRuntime", "PilotClawLayoutABI"])
    ]
)
