import AppKit

open class QLFileThumbnailRequest: NSObject {
    open var fileURL: URL
    open var maximumSize: CGSize
    open var scale: CGFloat
    public init(fileURL: URL, maximumSize: CGSize, scale: CGFloat) {
        self.fileURL = fileURL
        self.maximumSize = maximumSize
        self.scale = scale
    }
}

open class QLThumbnailReply: NSObject {
    public init(contextSize: CGSize, drawing: @escaping (CGContext) -> Bool) {}
}

open class QLThumbnailProvider: NSObject {
    public override init() { super.init() }
    open func provideThumbnail(for request: QLFileThumbnailRequest,
                               _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        handler(nil, nil)
    }
}
