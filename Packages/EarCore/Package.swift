// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EarCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "EarCore", targets: ["EarCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift.git", from: "2.55.9")
    ],
    targets: [
        .target(
            name: "EarCore",
            dependencies: [
                .product(name: "Supabase", package: "supabase-swift")
            ]
        ),
        .testTarget(name: "EarCoreTests", dependencies: ["EarCore"])
    ]
)
