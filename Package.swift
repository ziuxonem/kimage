// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "kimage",
    platforms: [.macOS(.v13)],
    targets: [.executableTarget(name: "kimage", path: "Sources/kimage")]
)
