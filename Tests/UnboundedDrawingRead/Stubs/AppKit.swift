@_exported import Foundation
@_exported import ImageIO

public typealias NSSize = CGSize
public typealias NSRect = CGRect

public struct Selector {
    public init(_ value: String) {}
}

open class NSViewController: NSObject {
    public override init() { super.init() }
    public init(nibName: String?, bundle: Bundle?) {}
}

open class NSWindow: NSObject {
    public enum TabbingMode { case automatic, preferred, disallowed }
    public init(contentViewController: NSViewController) {}
    open func setContentSize(_ size: NSSize) {}
    open var minSize: NSSize = .zero
    open var tabbingMode: TabbingMode = .automatic
    open func center() {}
}

open class NSWindowController: NSObject {
    public init(window: NSWindow?) {}
    open var shouldCascadeWindows: Bool = false
}

/// Stand-in for AppKit's NSDocument reading chain.
/// `read(from:ofType:)` (URL) builds the bytes the way NSDocument.h describes:
/// the default URL reader ends in `regularFileContents` and then
/// `read(from:ofType:)` (Data). That materializes the whole file before the
/// data override runs.
open class NSDocument: NSObject {
    public enum ChangeType { case changeDone, changeCleared, changeReadOtherContents }
    open class var autosavesInPlace: Bool { false }
    open var fileURL: URL?
    public override init() { super.init() }

    open func read(from url: URL, ofType typeName: String) throws {
        let data = try Data(contentsOf: url)
        try read(from: data, ofType: typeName)
    }

    open func read(from data: Data, ofType typeName: String) throws {}

    open func data(ofType typeName: String) throws -> Data { Data() }
    open func makeWindowControllers() {}
    open func addWindowController(_ windowController: NSWindowController) {}
    open func updateChangeCount(_ change: ChangeType) {}
    open func save(_ sender: Any?) {}
    open func saveAs(_ sender: Any?) {}
    open func duplicate(_ sender: Any?) {}
    open func canClose(withDelegate delegate: Any, shouldClose shouldCloseSelector: Selector?,
                       contextInfo: UnsafeMutableRawPointer?) {}
}

open class NSBitmapImageRep: NSObject {
    public init?(data: Data) { nil }
    open var pixelsWide: Int { 0 }
    open var pixelsHigh: Int { 0 }
}
