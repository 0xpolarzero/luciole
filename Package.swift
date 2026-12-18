// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Luciole",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "LucioleCore", targets: ["LucioleCore"]),
        .executable(name: "Luciole", targets: ["Luciole"])
    ],
    targets: [
        .target(
            name: "LucioleCore",
            path: "Sources/LucioleCore"
        ),
        .executableTarget(
            name: "Luciole",
            dependencies: ["LucioleCore"],
            path: "Sources/Luciole",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications")
            ]
        ),
        .testTarget(
            name: "LucioleCoreTests",
            dependencies: ["LucioleCore"],
            path: "Tests/LucioleCoreTests"
        )
    ]
)
