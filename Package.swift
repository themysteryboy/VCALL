// swift-tools-version: 6.0
import PackageDescription
import Foundation

let libraries = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(".build/kws/lib").path

let package = Package(
    name: "VCALL",
    platforms: [.macOS("14.2")],
    targets: [
        .target(name: "CallState"),
        .target(name: "VoiceTap", cSettings: [.unsafeFlags(["-fobjc-arc"])],
                linkerSettings: [.linkedFramework("CoreAudio")]),
        .systemLibrary(name: "CSherpa"),
        .executableTarget(name: "VCALL", dependencies: ["CallState", "CSherpa", "VoiceTap"], swiftSettings: ProcessInfo.processInfo.environment["VCALL_PRACTICE_ONLY"] == "1" ? [.define("PRACTICE_ONLY")] : [], linkerSettings: [
            .unsafeFlags(["-L", libraries]),
            .linkedLibrary("sherpa-onnx-c-api"), .linkedLibrary("sherpa-onnx-core"),
            .linkedLibrary("kaldi-native-fbank-core"), .linkedLibrary("kissfft-float"),
            .linkedLibrary("sherpa-onnx-kaldifst-core"), .linkedLibrary("sherpa-onnx-fst"),
            .linkedLibrary("sherpa-onnx-fstfar"), .linkedLibrary("kaldi-decoder-core"),
            .linkedLibrary("ssentencepiece_core"), .linkedLibrary("onnxruntime"),
            .linkedLibrary("c++"), .linkedFramework("Accelerate"), .linkedFramework("CoreML")
        ]),
        .testTarget(name: "CallStateTests", dependencies: ["CallState", "VCALL", "VoiceTap"])
    ]
)
