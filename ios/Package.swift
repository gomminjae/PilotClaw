// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "PilotClawIOS",
    products: [
        .library(name: "SwiftUI", targets: ["SwiftUI"]),
        .library(name: "UIKit", targets: ["UIKit"]),
        .library(name: "WebKit", targets: ["WebKit"]),
        .library(name: "CoreGraphics", targets: ["CoreGraphics"]),
        .library(name: "QuartzCore", targets: ["QuartzCore"]),
        .library(name: "ImageIO", targets: ["ImageIO"]),
        .library(name: "Combine", targets: ["Combine"]),
        .library(name: "SwiftData", targets: ["SwiftData"]),
        .library(name: "Kingfisher", targets: ["PilotClawStaticKingfisher"])
    ],
    dependencies: [
        .package(url: "https://github.com/OpenCombine/OpenCombine.git", exact: "0.14.0"),
        .package(
            url: "https://github.com/codelynx/SwiftOpenUI.git",
            revision: "be517e1c1b5a4e296ac1446ccfe319fe983b5ffe"
        )
    ],
    targets: [
        .systemLibrary(name: "PilotClawLayoutABI"),
        .target(
            name: "PilotClawRuntime",
            swiftSettings: [.enableExperimentalFeature("Extern", .when(platforms: [.wasi]))]
        ),
        .target(name: "SwiftUI", dependencies: [
            "Combine",
            .target(name: "DeveloperToolsSupport", condition: .when(platforms: [.wasi])),
            "PilotClawRuntime",
            "UIKit",
            .product(name: "SwiftOpenUI", package: "SwiftOpenUI")
        ]),
        .target(name: "DeveloperToolsSupport", dependencies: [.product(name: "SwiftOpenUI", package: "SwiftOpenUI")]),
        .target(name: "UIKit", dependencies: ["PilotClawRuntime", "PilotClawLayoutABI", "CoreGraphics", "QuartzCore"]),
        .target(name: "QuartzCore", dependencies: ["CoreGraphics"]),
        .target(name: "SwiftData", swiftSettings: [.enableExperimentalFeature("Extern", .when(platforms: [.wasi]))]),
        .target(name: "Combine", dependencies: [.product(name: "OpenCombine", package: "OpenCombine")]),
        .target(name: "WebKit", dependencies: ["UIKit", "PilotClawRuntime"]),
        .target(name: "CoreGraphics", dependencies: ["PilotClawLayoutABI"]),
        .target(name: "ImageIO", dependencies: ["CoreGraphics"]),
        .target(
            name: "PilotClawStaticKingfisher",
            dependencies: ["SwiftUI", "UIKit", "ImageIO", "PilotClawRuntime"],
            path: "Sources/Kingfisher"
        )
    ]
)
