// swift-tools-version: 6.0
import PackageDescription

// Kestrel Surgical — standalone product package. The deterministic core
// (SurgeonKit: library, procedure data, parsing, de-identification) builds
// and verifies with Foundation/CryptoKit only (ADR-003); CryptoKit is a
// system framework. The ONE external dependency this package carries is the
// ONNX Runtime C API wrapper (readdle/swift-onnxruntime, MIT) — and only the
// MedKitNER module consumes it, so the core's zero-dependency property and
// the app's link surface stay exactly as they were (ADR-004).
let package = Package(
    name: "kestrel-surgical",
    platforms: [.macOS(.v13)],
    dependencies: [        // ONNX Runtime 1.20.1 as a universal (arm64+x86_64) macOS
        // xcframework. Pinned exact: the binary is fetched by checksum at
        // resolve time, and the NER model artifact is hash-pinned against a
        // known-good runtime pairing — floating either would break the pin.
        .package(url: "https://github.com/readdle/swift-onnxruntime.git", exact: "1.20.1"),
    ],
    targets: [
        .target(
            name: "SurgeonKit",
            path: "Sources/SurgeonKit"),
        // The v1 NER provider: OpenMed's ONNX token-classification artifact
        // behind SurgeonKit's NERProvider seam. MedKit-bound (Apache-2.0);
        // Swift language mode 6 with strict concurrency.
        .target(
            name: "MedKitNER",
            dependencies: [
                "SurgeonKit",
                .product(name: "CONNXRuntime", package: "swift-onnxruntime"),
            ],
            path: "Sources/MedKitNER",
            swiftSettings: [.swiftLanguageMode(.v6)]),
        .executableTarget(
            name: "surgeon-checks",
            dependencies: ["SurgeonKit", "MedKitNER"],
            path: "Sources/surgeon-checks"),
        // Mission 2.6: the app target links MedKitNER so the ONNX NER
        // provider runs in-process behind the NERProvider seam. The link
        // surface stays deliberate: the app holds the provider only to
        // hand it to SurgeonKit's link layer as `any NERProvider` — the
        // deterministic core (SurgeonKit) still cannot name MedKitNER.
        .executableTarget(
            name: "KestrelSurgicalApp",
            dependencies: ["SurgeonKit", "MedKitNER"],
            path: "Sources/KestrelSurgicalApp"),
    ],
    // Language modes (ADR-004): tools-version 6.0 defaults targets to the
    // Swift 6 language mode, which the pre-existing SurgeonKit/app/checks
    // code was not written for — those stay in v5 exactly as they built
    // before. MedKitNER, the ONNX NER v1 module, is written FOR Swift 6
    // with strict concurrency and opts in per-target above.
    swiftLanguageModes: [.v5]
)
