// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "DayCore", platforms: [.iOS(.v26), .macOS(.v26)], products: [.library(name: "DayCore", targets: ["DayCore"])], targets: [.target(name: "DayCore"), .testTarget(name: "DayCoreTests", dependencies: ["DayCore"])])
