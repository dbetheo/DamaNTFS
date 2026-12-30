// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DamaNTFS",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "DamaNTFS", targets: ["DamaNTFS"])],
    targets: [.executableTarget(name: "DamaNTFS")]
)
