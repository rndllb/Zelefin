// swift-tools-version:6.0
import PackageDescription

// libmpv for the iOS, tvOS, and Mac Catalyst player. The xcframework is built by Apple/scripts/build-mpv.sh and is not in git.
let package = Package(
    name: "ZelefinMPV",
    platforms: [.iOS(.v18), .tvOS(.v18)],
    products: [
        .library(name: "ZelefinMPV", targets: ["ZelefinMPV"])
    ],
    targets: [
        .binaryTarget(name: "ZelefinMPV", path: "ZelefinMPV.xcframework")
    ]
)
