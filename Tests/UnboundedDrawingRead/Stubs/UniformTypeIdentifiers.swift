public struct UTType: Hashable {
    public var identifier: String
    public init(_ identifier: String) { self.identifier = identifier }
    public init?(filenameExtension: String) { self.identifier = filenameExtension }
    public var preferredMIMEType: String? { nil }
    public static let plainText = UTType("public.plain-text")
    public static let png = UTType("public.png")
}
