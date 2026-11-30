import AppKit
import UniformTypeIdentifiers

open class QLFilePreviewRequest: NSObject {
    open var fileURL: URL
    public init(fileURL: URL) { self.fileURL = fileURL }
}

open class QLPreviewReply: NSObject {
    public init(dataOfContentType contentType: UTType, contentSize: CGSize,
                contentProvider: @escaping (QLPreviewReply) -> Data) {}
}

public protocol QLPreviewProvider: AnyObject {}
public protocol QLPreviewingController: AnyObject {}
