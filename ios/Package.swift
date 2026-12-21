// swift-tools-version: 6.4

import PackageDescription
import Foundation

guard let swiftOpenUI = ProcessInfo.processInfo.environment["PILOTCLAW_SWIFTOPENUI_PATH"] else {
    fatalError("Set PILOTCLAW_SWIFTOPENUI_PATH using scripts/prepare_swift_open_ui.py before building PilotClawIOS.")
}

let package = Package(
    name: "PilotClawIOS",
    products: [
        .library(name: "PilotClawRuntime", targets: ["PilotClawRuntime"]),
        .library(name: "SwiftUI", targets: ["SwiftUI"]),
        .library(name: "UIKit", targets: ["UIKit"]),
        .library(name: "WebKit", targets: ["WebKit"]),
        .library(name: "CoreGraphics", targets: ["CoreGraphics"]),
        .library(name: "QuartzCore", targets: ["QuartzCore"]),
        .library(name: "ImageIO", targets: ["ImageIO"]),
        .library(name: "Combine", targets: ["Combine"]),
        .library(name: "Dispatch", targets: ["PilotClawDispatch"]),
        .library(name: "PilotClawFoundation", targets: ["PilotClawFoundation"]),
        .library(name: "FoundationNetworking", targets: ["FoundationNetworking"]),
        .library(name: "ObjectiveC", targets: ["ObjectiveC"]),
        .library(name: "Security", targets: ["Security"]),
        .library(name: "os", targets: ["os"]),
        .library(name: "OSLog", targets: ["OSLog"]),
        .library(name: "SwiftData", targets: ["SwiftData"]),
        .library(name: "Kingfisher", targets: ["PilotClawStaticKingfisher"])
    ],
    dependencies: [
        .package(url: "https://github.com/OpenCombine/OpenCombine.git", exact: "0.14.0"),
        .package(path: swiftOpenUI)
    ],
    targets: [
        .systemLibrary(name: "PilotClawLayoutABI"),
        .target(
            name: "PilotClawRuntime", dependencies: ["PilotClawLayoutABI"],
            swiftSettings: [.enableExperimentalFeature("Extern", .when(platforms: [.wasi]))]
        ),
        .target(name: "SwiftUI", dependencies: [
            "Combine", "CoreGraphics",
            .target(name: "DeveloperToolsSupport", condition: .when(platforms: [.wasi])),
            "PilotClawRuntime",
            "UIKit",
            .product(name: "SwiftOpenUI", package: "SwiftOpenUI")
        ]),
        .target(name: "DeveloperToolsSupport", dependencies: [.product(name: "SwiftOpenUI", package: "SwiftOpenUI")]),
        // The preview CLI aliases this target to Dispatch for WASI guests.
        // Native builds use the distinct name so the SDK's Dispatch stays visible.
        .target(name: "PilotClawDispatch", dependencies: ["PilotClawRuntime"], path: "Sources/Dispatch"),
        .target(name: "UIKit", dependencies: [
            "PilotClawRuntime", "PilotClawLayoutABI", "CoreGraphics", "QuartzCore",
            .target(name: "PilotClawDispatch", condition: .when(platforms: [.wasi])),
            .target(name: "ObjectiveC", condition: .when(platforms: [.wasi]))
        ]),
        .target(name: "QuartzCore", dependencies: ["CoreGraphics"]),
        .target(name: "ObjectiveC"),
        .target(name: "Security"),
        .target(name: "os"),
        .target(name: "OSLog", dependencies: ["os"]),
        .target(name: "PilotClawFoundation", dependencies: [
            "PilotClawRuntime", .target(name: "PilotClawDispatch", condition: .when(platforms: [.wasi]))
        ]),
        .target(name: "Combine", dependencies: [
            .product(name: "OpenCombine", package: "OpenCombine"),
            .target(name: "PilotClawFoundation", condition: .when(platforms: [.wasi]))
        ]),
        .target(name: "FoundationNetworking", dependencies: [
            "PilotClawRuntime", .target(name: "PilotClawFoundation", condition: .when(platforms: [.wasi]))
        ]),
        .target(name: "SwiftData", dependencies: [.target(name: "SwiftUI", condition: .when(platforms: [.wasi]))],
                swiftSettings: [.enableExperimentalFeature("Extern", .when(platforms: [.wasi]))]),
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
