// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "Network",
    products: [.library(name: "Network", targets: ["Network"])],
    dependencies: [.package(path: "..")],
    targets: [
        .target(name: "Network", dependencies: [
            .product(name: "PilotClawRuntime", package: "ios"),
            .product(name: "Dispatch", package: "ios", moduleAliases: ["PilotClawDispatch": "Dispatch"])
        ])
    ]
)
