// swift-tools-version:5.9
import PackageDescription
let package = Package(
  name: "LBCore", platforms: [.macOS(.v13), .iOS(.v17)],
  products: [.library(name: "LBCore", targets: ["LBCore"])],
  targets: [
    .target(name: "LBCore", path: "Sources/LBCore"),
    .executableTarget(name: "coretest", dependencies: ["LBCore"], path: "Sources/coretest"),
  ]
)
