// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "TheVault",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "TheVaultApp", targets: ["TheVaultApp"]),
        .executable(name: "VaultAIEngine", targets: ["VaultAIEngine"]),
        .executable(name: "TheVaultTestHarness", targets: ["TheVaultTestHarness"]),
        .library(name: "VaultCore", targets: ["VaultCore"]),
        .library(name: "VaultEditor", targets: ["VaultEditor"]),
        .library(name: "VaultAI", targets: ["VaultAI"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "6.29.0")
    ],
    targets: [
        .target(
            name: "VaultCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            exclude: ["Info.plist"]
        ),
        .target(
            name: "VaultAI",
            dependencies: [
                "VaultCore"
            ],
            exclude: ["Info.plist"]
        ),
        .target(
            name: "VaultEditor",
            dependencies: [
                "VaultCore"
            ],
            exclude: ["Info.plist"]
        ),
        .executableTarget(
            name: "TheVaultApp",
            dependencies: [
                "VaultAI",
                "VaultCore",
                "VaultEditor"
            ],
            exclude: ["Info.plist"]
        ),
        .executableTarget(
            name: "VaultAIEngine",
            dependencies: [
                "VaultAI",
                "VaultCore"
            ],
            resources: [
                .process("Resources")
            ]
        ),
        .executableTarget(
            name: "TheVaultTestHarness",
            dependencies: [
                "VaultAI",
                "VaultCore"
            ]
        )
    ]
)
