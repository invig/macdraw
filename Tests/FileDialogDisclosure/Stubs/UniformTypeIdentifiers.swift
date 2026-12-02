import Foundation

public class UTType: NSObject {
    public let identifier: String

    public init(_ identifier: String) {
        self.identifier = identifier
    }

    public convenience init?(filenameExtension: String) {
        self.init(filenameExtension.isEmpty ? "public.data" : "public.\(filenameExtension.lowercased())")
    }

    public var preferredMIMEType: String? {
        switch identifier {
        case "public.png": return "image/png"
        case "public.jpeg", "public.jpg": return "image/jpeg"
        default: return "application/octet-stream"
        }
    }

    public static let image = UTType("public.image")
    public static let png = UTType("public.png")
    public static let jpeg = UTType("public.jpeg")
    public static let gif = UTType("public.gif")
    public static let webP = UTType("public.webp")
    public static let svg = UTType("public.svg-image")
    public static let bmp = UTType("com.microsoft.bmp")
    public static let tiff = UTType("public.tiff")
    public static let heic = UTType("public.heic")
    public static let ico = UTType("com.microsoft.ico")
    public static let plainText = UTType("public.plain-text")
    public static let json = UTType("public.json")
    public static let folder = UTType("public.folder")

    /// Extensions an image file dialog is allowed to return. Mirrors the image
    /// types Excalidraw's Insert image action asks for, plus the types that
    /// conform to public.image on macOS.
    public static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "ico", "avif", "jfif",
        "tif", "tiff", "heic", "heif",
    ]

    public func conforms(to other: UTType) -> Bool {
        if identifier == other.identifier { return true }
        if other.identifier == "public.image" {
            return Self.imageExtensions.contains { identifier.contains($0) || Self.extensionMatches(identifier: identifier, ext: $0) }
                || identifier == "public.image"
                || identifier.hasPrefix("public.") && Self.imageExtensions.contains(where: { identifier.hasSuffix($0) || identifier.contains($0) })
        }
        return false
    }

    private static func extensionMatches(identifier: String, ext: String) -> Bool {
        identifier == "public.\(ext)" || identifier.hasSuffix(".\(ext)") || identifier.contains(ext)
    }

    public static func forFileExtension(_ ext: String) -> UTType {
        let lower = ext.lowercased()
        if imageExtensions.contains(lower) || lower == "jpg" { return UTType("public.\(lower == "jpg" ? "jpeg" : lower)") }
        if lower == "txt" { return .plainText }
        if lower == "json" { return .json }
        return UTType("public.\(lower)")
    }
}
