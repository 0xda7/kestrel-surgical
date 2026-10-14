// swift-tools-version: 5.9
import PackageDescription

// Kestrel Surgical — standalone product package. Deliberately NO dependency
// on the Kestrel Engineer engine or any external package: the deterministic
// core (library, procedure data, parsing, de-identification) must build and
// verify in isolation (ADR-003). CryptoKit is a system framework.
let package = Package(
    name: "kestrel-surgical",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "SurgeonKit",
            path: "Sources/SurgeonKit"),
        .executableTarget(
            name: "surgeon-checks",
            dependencies: ["SurgeonKit"],
            path: "Sources/surgeon-checks"),
        .executableTarget(
            name: "KestrelSurgicalApp",
            dependencies: ["SurgeonKit"],
            path: "Sources/KestrelSurgicalApp"),
    ]
)
