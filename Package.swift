// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Volley",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Volley", targets: ["Volley"])],
    targets: [
        .target(name: "MailTransport", linkerSettings: [.linkedLibrary("curl")]),
        .executableTarget(name: "Volley", dependencies: ["MailTransport"]),
        .testTarget(name: "VolleyTests", dependencies: ["Volley"])
    ]
)
