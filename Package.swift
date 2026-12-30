// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TinyDictate",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "TinyDictate", targets: ["TinyDictateApp"])],
    targets: [
        .systemLibrary(name: "CTinyASR"),
        // Run scripts/build_tinyasr.sh first: it produces build/tinyasr/lib/libtinyasr.a.
        .target(name: "TinyDictateCore", dependencies: ["CTinyASR"],
                linkerSettings: [.unsafeFlags(["-Lbuild/tinyasr/lib"])]),
        .executableTarget(name: "TinyDictateApp", dependencies: ["TinyDictateCore"]),
        .testTarget(name: "TinyDictateCoreTests", dependencies: ["TinyDictateCore"],
                    resources: [.copy("Resources")]),
    ]
)
