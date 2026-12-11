public class UTType: Equatable {
    public let identifier: String
    public init(_ identifier: String) { self.identifier = identifier }
    public init?(filenameExtension: String) { self.identifier = filenameExtension }
    public var preferredMIMEType: String? { nil }
    public static let png = UTType("public.png")
    public static let svg = UTType("public.svg-image")
    public static func == (lhs: UTType, rhs: UTType) -> Bool { lhs.identifier == rhs.identifier }
}
