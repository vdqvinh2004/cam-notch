// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CamNotch",
    defaultLocalization: "en",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "CamNotch", targets: ["CamNotch"])],
    // CamKit: the Cam Group's shared design components, language, About panel and GitHub release updates.
    dependencies: [.package(url: "https://github.com/vdqvinh2004/cam-kit", exact: "0.10.0")],
    targets: [
        .target(name: "CamNotchCore"),
        .target(name: "MediaBridge", publicHeadersPath: "include", cSettings: [.unsafeFlags(["-fobjc-arc"])]),
        .executableTarget(name: "CamNotch", dependencies: ["CamNotchCore", "MediaBridge", .product(name: "CamKit", package: "cam-kit")],
                          resources: [.process("Resources")]),
        .testTarget(name: "CamNotchCoreTests", dependencies: ["CamNotchCore", "MediaBridge"]),
        .testTarget(name: "CamNotchAppTests", dependencies: ["CamNotch", "CamNotchCore", .product(name: "CamKit", package: "cam-kit")])
    ]
)
