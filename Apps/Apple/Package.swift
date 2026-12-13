// swift-tools-version: 6.2
import Foundation
import PackageDescription

// The oldest macOS the app runs on, which `platforms` declares and the stamp of `todo-mac` below repeats.
let macOSDeployment = "14.0"

// The version of the macOS SDK the build links against, the one `scripts/mac-sdk-stamp.sh` compares `todo-mac`'s
// stamp with, asked of the same `xcrun`, so that a new Xcode moves both; nil where there is no `xcrun` to ask, and
// then the stamp is Swift Build's and the script fails by name (#241).
let macOSSDK: String? = {
    let xcrun = Process()
    xcrun.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    xcrun.arguments = ["--sdk", "macosx", "--show-sdk-version"]
    let output = Pipe()
    xcrun.standardOutput = output
    guard (try? xcrun.run()) != nil else { return nil }
    let printed = output.fileHandleForReading.readDataToEndOfFile()
    xcrun.waitUntilExit()
    let version = String(decoding: printed, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    return xcrun.terminationStatus == 0 && !version.isEmpty ? version : nil
}()

let package = Package(
    name: "todo-apple",
    // The first releases with Observation, which the host is built on. The Mac runs the app from `todo-mac` below,
    // and iPhone and iPad from the app target of `Todo.xcodeproj`; watchOS is declared so that the macOS job
    // compiles `TodoAppleUI` for it, the library its app target will import (ADR-0008).
    platforms: [.macOS(macOSDeployment), .iOS(.v17), .watchOS(.v10)],
    // The library the app target of `Todo.xcodeproj` links. That target names a product of this package, and with
    // none declared Xcode 27.1 stopped its build with "Missing package product" (probed 2026-10-20); `todo-mac`
    // depends on the library's target and needs no product.
    products: [.library(name: "TodoAppleUI", targets: ["TodoAppleUI"])],
    dependencies: [
        // Named after the root manifest's own `name`, because SwiftPM names an unnamed path dependency after
        // the directory it points at, and a clone into a directory not called `todo-app` would then resolve
        // none of the products below (probed 2026-10-08 with Swift 6.3.3 and Xcode's 6.2.4, a copy of the
        // repository under another name).
        .package(name: "todo-core", path: "../.."),
        // Apple's model of `project.xcproj`, the Xcode project's file, which `ProjectFileTests` decodes, and the
        // home of `xcprojformatter`, which keeps that file canonical when run from here through `swift run`
        // (ADR-0008, amended 2026-10-14). Exact, because the format and the library are weeks old.
        .package(url: "https://github.com/apple/xcode-project-format", exact: "0.1.0"),
        // westron's SwiftUI components and the accessors of its tokens, which the redesigned screens are drawn with
        // (#258), at the revision the root manifest pins for the models' vocabulary, which must be the same one.
        .package(url: "https://github.com/maldrakar/westron", revision: "9fd6ebffb50d7a11cbb27c788b260b3cd906d529"),
    ],
    targets: [
        .target(name: "TodoAppleUI", dependencies: [
            .product(name: "AppFeature", package: "todo-core"),
            .product(name: "DesignSystem", package: "todo-core"),
            .product(name: "DesignSystemComponents", package: "todo-core"),
            .product(name: "DeviceFile", package: "todo-core"),
            .product(name: "FeatureModule", package: "todo-core"),
            .product(name: "QuickEntryFeature", package: "todo-core"),
            .product(name: "TaskListFeature", package: "todo-core"),
            .product(name: "TaskScreenFeature", package: "todo-core"),
            .product(name: "TaskViewListFeature", package: "todo-core"),
            .product(name: "TodoCore", package: "todo-core"),
            .product(name: "WestronUI", package: "westron"),
        ]),
        // The `@main`, and the activation an executable without a bundle needs: the app is `TodoAppleUI`, and the
        // iOS app target of `Todo.xcodeproj`, whose `@main` is `Sources/todo-ios`, outside every target here,
        // imports it the same way (ADR-0008). Its linker is told the SDK's version itself, because Swift Build, the
        // build system of SwiftPM 6.4, stamps the executable's LC_BUILD_VERSION with the deployment target as the
        // SDK, `sdk 14.0`, and SwiftUI on macOS 27 then takes the path of the releases before 26, which draws the
        // sidebar's rows 40 pt below where it hit-tests them, so a click selects the row below (#241).
        .executableTarget(
            name: "todo-mac",
            dependencies: ["TodoAppleUI"],
            linkerSettings: macOSSDK.map { sdk in
                [.unsafeFlags(["-Xlinker", "-platform_version", "-Xlinker", "macos", "-Xlinker", macOSDeployment,
                               "-Xlinker", sdk])]
            } ?? []
        ),
        .testTarget(name: "TodoAppleUITests", dependencies: [
            "TodoAppleUI",
            .product(name: "AppFeature", package: "todo-core"),
            .product(name: "DesignSystem", package: "todo-core"),
            .product(name: "DesignSystemComponents", package: "todo-core"),
            .product(name: "DeviceFile", package: "todo-core"),
            .product(name: "FeatureModule", package: "todo-core"),
            .product(name: "TaskListFeature", package: "todo-core"),
            .product(name: "TaskViewListFeature", package: "todo-core"),
            .product(name: "TodoCore", package: "todo-core"),
        ]),
        .testTarget(name: "ProjectFileTests", dependencies: [
            .product(name: "XcodeProjectFormat", package: "xcode-project-format"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
