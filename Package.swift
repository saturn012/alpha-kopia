// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LocalClipboard",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "LocalClipboard", targets: ["LocalClipboard"]),
               .executable(name: "ClipboardChecks", targets: ["ClipboardChecks"])],
    targets: [.target(name: "ClipboardCore"),
              .executableTarget(name: "LocalClipboard", dependencies: ["ClipboardCore"]),
              .executableTarget(name: "ClipboardChecks", dependencies: ["ClipboardCore"])]
)
