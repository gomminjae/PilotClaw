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
        .library(name: "Dispatch", targets: ["PilotClawDispatch"]),
        .library(name: "SwiftData", targets: ["SwiftData"]),
        .library(name: "Kingfisher", targets: ["Kingfisher"])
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
        .target(name: "SwiftUI", dependencies: ["Combine", "CoreGraphics", "PilotClawRuntime", "UIKit", .product(name: "SwiftOpenUI", package: "SwiftOpenUI")]),
        // The preview CLI aliases this target to Dispatch for WASI guests.
        // Native builds use the distinct name so the SDK's Dispatch stays visible.
        .target(name: "PilotClawDispatch", dependencies: ["PilotClawRuntime"], path: "Sources/Dispatch"),
        .target(name: "UIKit", dependencies: [
            "PilotClawRuntime", "PilotClawLayoutABI", "CoreGraphics", "QuartzCore",
            .target(name: "PilotClawDispatch", condition: .when(platforms: [.wasi]))
        ]),
        .target(name: "QuartzCore", dependencies: ["CoreGraphics"]),
        .target(name: "SwiftData", swiftSettings: [.enableExperimentalFeature("Extern", .when(platforms: [.wasi]))]),
        .target(name: "Combine", dependencies: [.product(name: "OpenCombine", package: "OpenCombine")]),
        .target(name: "WebKit", dependencies: ["UIKit", "PilotClawRuntime"]),
        .target(name: "CoreGraphics", dependencies: ["PilotClawLayoutABI"]),
        .target(name: "ImageIO", dependencies: ["CoreGraphics"]),
        .target(name: "Kingfisher", dependencies: ["SwiftUI", "UIKit", "ImageIO", "PilotClawRuntime"])
    ]
)
