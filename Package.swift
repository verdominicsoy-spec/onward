// swift-tools-version:5.9
// Lets the navigation logic be tested on its own with `swift test`. The app itself builds from Onward.xcodeproj.
import PackageDescription
let package = Package(name: "Core", targets: [
    .target(name: "Core", path: "Core"),
    .testTarget(name: "CoreTests", dependencies: ["Core"], path: "CoreTests", resources: [.copy("Fixtures")]),
])
