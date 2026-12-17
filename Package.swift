// swift-tools-version: 6.2
import Foundation
import PackageDescription

// A verified local copy of the same release can be used on offline build machines.
let localSparkle = ProcessInfo.processInfo.environment["RELAY_LOCAL_SPARKLE"] == "1"
let sparkle: Target = localSparkle
    ? .binaryTarget(name: "Sparkle", path: ".deps/sparkle/Sparkle.xcframework")
    : .binaryTarget(
        name: "Sparkle",
        url: "https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-for-Swift-Package-Manager.zip",
        checksum: "4c2e48a3e50ebcc2c88a58a4c7264a1a99c3c31857ce754357afb9cdb323022a"
    )

let package = Package(
    name: "Relay",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "Relay", targets: ["Relay"])],
    targets: [
        sparkle,
        .target(name: "RelayCore"),
        .executableTarget(
            name: "Relay", dependencies: ["RelayCore", "Sparkle"],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .executableTarget(name: "RelayCoreTests", dependencies: ["RelayCore"], path: "Tests/RelayCoreTests")
    ]
)
