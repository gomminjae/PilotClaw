// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "SwiftCounter",
    dependencies: [.package(path: "../../ios")],
    targets: [
        .executableTarget(
            name: "SwiftCounter",
            dependencies: [.product(name: "SwiftUI", package: "ios", condition: .when(platforms: [.wasi]))],
            linkerSettings: [
                .unsafeFlags(
                    [
                        "-Xclang-linker", "-mexec-model=reactor",
                        "-Xlinker", "--export=pilotclaw_mount",
                        "-Xlinker", "--export=pilotclaw_tap",
                    ],
                    .when(platforms: [.wasi])
                )
            ]
        )
    ]
)
