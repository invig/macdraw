// swift-tools-version: 6.0
import PackageDescription

// Builds the app sources that install a library (unmodified) against stand-ins for
// AppKit and WebKit, then drives LibraryImporter the way a macdraw:// link does.
let package = Package(
    name: "LibrarySubstitutionTests",
    targets: [
        .target(
            name: "UniformTypeIdentifiers",
            path: "Shims/UniformTypeIdentifiers",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "AppKit",
            dependencies: ["UniformTypeIdentifiers"],
            path: "Shims/AppKit",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "WebKit",
            dependencies: ["AppKit"],
            path: "Shims/WebKit",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "MacDrawLibrary",
            dependencies: ["AppKit", "WebKit", "UniformTypeIdentifiers"],
            path: ".",
            exclude: ["Shims", "TestCases", ".build", "fake_github.py", "run.sh", ".gitignore"],
            sources: [
                "AppSources/LibraryImporter.swift",
                "AppSources/LibraryStore.swift",
                "AppSources/BundleSchemeHandler.swift",
                "AppSources/ExcalidrawDocument.swift",
                "Support/EditorInstallDouble.swift",
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "LibrarySubstitutionTests",
            dependencies: ["MacDrawLibrary", "AppKit", "WebKit"],
            path: "TestCases",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
