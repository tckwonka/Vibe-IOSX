// swift-tools-version:5.9
// Rechnet ohne UIKit, damit die Tests auch unter Linux und Windows laufen. Die App uebersetzt dieselben Dateien direkt mit.
import PackageDescription
let package = Package(name: "DeskCore", targets: [
    .target(name: "DeskCore"),
    .testTarget(name: "DeskCoreTests", dependencies: ["DeskCore"]),
])
