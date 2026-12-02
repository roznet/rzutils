// swift-tools-version:6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

// Existing targets stay in Swift 5 mode, new ones are Swift 6 (designs/columns-and-units.md).
let swift5: [SwiftSetting] = [.swiftLanguageMode(.v5)]
let swift6: [SwiftSetting] = [.swiftLanguageMode(.v6)]

// Pure Swift, builds on Linux.
var products: [Product] = [
    .library(name: "RZColumns", targets: ["RZUnits", "RZColumns"]),
    .library(name: "RZChartSpec", targets: ["RZChartSpec"]),
]
var dependencies: [Package.Dependency] = []
var targets: [Target] = [
    .target(name: "RZUnits", swiftSettings: swift6),
    .target(name: "RZColumns", dependencies: ["RZUnits"], swiftSettings: swift6),
    .target(name: "RZChartSpec", dependencies: ["RZColumns", "RZUnits"], swiftSettings: swift6),
    .testTarget(name: "RZColumnsTests", dependencies: ["RZUnits", "RZColumns", "RZChartSpec"], swiftSettings: swift6),
]

// Objective-C and Apple frameworks: not on Linux.
#if !os(Linux)
products += [
    // Products define the executables and libraries a package produces, and make them visible to other packages.
    .library(name: "RZData", targets: ["RZData"]),
    .library(name: "RZUtils", targets: ["RZUtils"]),
    .library(name: "RZUtilsUniversal", targets: ["RZUtilsUniversal"]),
    .library(name: "RZUtilsSwift", targets: ["RZUtilsSwift"]),
    .library(name: "RZUtilsSwiftUI", targets: ["RZUtilsSwiftUI"]),
    .library(name: "RZCharts", targets: ["RZCharts"]),
]
dependencies += [
    // Dependencies declare other packages that this package depends on.
    .package(url: "https://github.com/ccgus/fmdb", from: "2.7.7"),
]
targets += [
    .target(name: "RZData", swiftSettings: swift5),
    .target(name: "RZUtils", dependencies: [.product(name: "FMDB", package: "fmdb")]),
    .target(name: "RZUtilsSwift", dependencies: ["RZUtils", "RZData", "RZColumns", "RZUnits"], swiftSettings: swift5),
    .target(name: "RZUtilsUniversal", dependencies: ["RZUtils"]),
    .target(name: "RZUtilsSwiftUI", dependencies: ["RZUtilsSwift"], swiftSettings: swift5),
    .target(name: "RZCharts", dependencies: ["RZChartSpec", "RZColumns", "RZUnits"], swiftSettings: swift6),
    .testTarget(name: "RZUtilsTests", dependencies: ["RZUtilsSwift", "RZUtils", "RZData", "RZUnits", "RZColumns"],
                swiftSettings: swift5),
    .testTarget(name: "RZUtilsObjCTests", dependencies: ["RZUtils", "RZUtilsUniversal"]),
]
#endif

let package = Package(
    name: "RZUtils",
    platforms: [
        .macOS(.v13), .iOS(.v16)
    ],
    products: products,
    dependencies: dependencies,
    targets: targets
)
