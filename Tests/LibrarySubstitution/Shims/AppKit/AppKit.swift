@_exported import Foundation
#if canImport(FoundationNetworking)
@_exported import FoundationNetworking
#endif
import UniformTypeIdentifiers

public enum NSTextAlignment { case right, left, natural }

/// Linux Swift has no Objective-C runtime. The app sources that this harness builds
/// only mention Selector in signatures; they do not form one with #selector.
public struct Selector {
    public let raw: String
    public init(_ raw: String) { self.raw = raw }
}

public struct NSPoint {
    public var x: CGFloat
    public var y: CGFloat
    public init(x: CGFloat, y: CGFloat) { self.x = x; self.y = y }
}

public struct NSSize {
    public var width: CGFloat
    public var height: CGFloat
    public init(width: CGFloat, height: CGFloat) { self.width = width; self.height = height }
}

public struct NSRect {
    public var origin: NSPoint
    public var size: NSSize
    public init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        origin = NSPoint(x: x, y: y)
        size = NSSize(width: width, height: height)
    }
}

open class NSView: NSObject {
    open var frame: NSRect = NSRect(x: 0, y: 0, width: 0, height: 0)
    open weak var window: NSWindow?
    open var translatesAutoresizingMaskIntoConstraints: Bool = false
    public override init() { super.init() }
    public init(frame: NSRect) {
        self.frame = frame
        super.init()
    }
    open func addSubview(_ view: NSView) {}
    open var fittingSize: NSSize { NSSize(width: 10, height: 10) }
    open var topAnchor: NSLayoutAnchor { NSLayoutAnchor() }
    open var bottomAnchor: NSLayoutAnchor { NSLayoutAnchor() }
    open var centerXAnchor: NSLayoutAnchor { NSLayoutAnchor() }
    open var leadingAnchor: NSLayoutAnchor { NSLayoutAnchor() }
}

open class NSLayoutAnchor: NSObject {
    open func constraint(equalTo anchor: NSLayoutAnchor, constant: CGFloat = 0) -> NSLayoutConstraint { NSLayoutConstraint() }
    open func constraint(greaterThanOrEqualTo anchor: NSLayoutAnchor, constant: CGFloat = 0) -> NSLayoutConstraint { NSLayoutConstraint() }
}

open class NSLayoutConstraint: NSObject {
    public static func activate(_ constraints: [NSLayoutConstraint]) {}
}

open class NSControl: NSView {
    public struct StateValue: Equatable {
        public let raw: Int
        public static let on = StateValue(raw: 1)
        public static let off = StateValue(raw: 0)
    }
    open var state: StateValue = .off
    open var isEnabled: Bool = true
    open weak var target: AnyObject?
    open var action: Selector?
}

open class NSButton: NSControl {
    public convenience init(checkboxWithTitle title: String, target: AnyObject?, action: Selector?) {
        self.init(frame: NSRect(x: 0, y: 0, width: 0, height: 0))
    }
}

open class NSPopUpButton: NSControl {
    private var titles: [String] = []
    open var indexOfSelectedItem: Int = 0
    open func addItems(withTitles titles: [String]) { self.titles = titles }
    open func selectItem(at index: Int) { indexOfSelectedItem = index }
}

open class NSTextField: NSView {
    open var alignment: NSTextAlignment = .natural
    public convenience init(labelWithString string: String) {
        self.init(frame: NSRect(x: 0, y: 0, width: 0, height: 0))
    }
}

public enum NSGridCellPlacement { case trailing }

open class NSGridColumn: NSObject {
    open var xPlacement: NSGridCellPlacement = .trailing
}

open class NSGridCell: NSObject {
    public static var emptyContentView: NSView { NSView() }
}

open class NSGridView: NSView {
    public init(views: [[NSView]]) { super.init() }
    open var rowSpacing: CGFloat = 0
    open var columnSpacing: CGFloat = 0
    open func column(at index: Int) -> NSGridColumn { NSGridColumn() }
}

open class NSViewController: NSObject {
    private var _view: NSView?
    private var loaded = false
    open var view: NSView {
        get {
            if !loaded {
                loaded = true
                loadView()
                viewDidLoad()
            }
            return _view ?? NSView()
        }
        set {
            _view = newValue
            loaded = true
        }
    }
    open func loadView() {}
    open func viewDidLoad() {}
    open func viewDidAppear() {}
    public init(nibName: String?, bundle: Bundle?) { super.init() }
    open func presentError(_ error: Error) {}
}

open class NSWindow: NSObject {
    public enum TabbingMode { case preferred }
    open var contentViewController: NSViewController?
    open weak var windowController: NSWindowController?
    open var minSize: NSSize = NSSize(width: 0, height: 0)
    open var tabbingMode: TabbingMode = .preferred
    public init(contentViewController: NSViewController) {
        self.contentViewController = contentViewController
        super.init()
        contentViewController.view.window = self
    }
    open func setContentSize(_ size: NSSize) {}
    open func center() {}
    open func makeKeyAndOrderFront(_ sender: Any?) {
        NSApplication.shared.noteWindow(self)
    }
}

open class NSWindowController: NSObject {
    open var window: NSWindow?
    open var document: AnyObject?
    open var shouldCascadeWindows: Bool = false
    public init(window: NSWindow?) {
        self.window = window
        super.init()
        window?.windowController = self
    }
}

open class NSDocument: NSObject {
    public enum ChangeType { case changeDone }
    private var controllers: [NSWindowController] = []
    open class var autosavesInPlace: Bool { false }
    open func addWindowController(_ windowController: NSWindowController) {
        controllers.append(windowController)
        windowController.document = self
        NSDocumentController.shared.register(self)
    }
    open func makeWindowControllers() {}
    open func updateChangeCount(_ change: ChangeType) {}
    open func read(from data: Data, ofType typeName: String) throws {}
    open func data(ofType typeName: String) throws -> Data { Data() }
    open func save(_ sender: Any?) {}
    open func saveAs(_ sender: Any?) {}
    open func duplicate(_ sender: Any?) {}
    open func canClose(withDelegate delegate: Any, shouldClose shouldCloseSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {}
}

open class NSDocumentController: NSObject {
    public static let shared = NSDocumentController()
    private var docs: [NSDocument] = []
    open var documents: [NSDocument] { docs }
    func register(_ document: NSDocument) {
        if !docs.contains(where: { $0 === document }) { docs.append(document) }
    }
    public func reset() { docs.removeAll() }
    open func openUntitledDocumentAndDisplay(_ displayDocument: Bool) throws -> NSDocument {
        NSDocument()
    }
}

open class NSApplication: NSObject {
    public struct ModalResponse: Equatable {
        public let raw: Int
        public static let alertFirstButtonReturn = ModalResponse(raw: 1000)
        public static let alertSecondButtonReturn = ModalResponse(raw: 1001)
        public static let OK = ModalResponse(raw: 1)
        public static let cancel = ModalResponse(raw: 0)
    }
    public static let shared = NSApplication()
    private var windows: [NSWindow] = []
    open var orderedWindows: [NSWindow] { windows }
    func noteWindow(_ window: NSWindow) {
        if !windows.contains(where: { $0 === window }) { windows.append(window) }
    }
    public func resetWindows() { windows.removeAll() }
    open func activate() {}
}

public var NSApp: NSApplication { NSApplication.shared }

public protocol NSMenuItemValidation: AnyObject {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool
}

open class NSMenuItem: NSObject {
    open var action: Selector?
    open var tag: Int = 0
}

open class NSAlert: NSObject {
    public enum Style { case warning, informational, critical }
    open var messageText: String = ""
    open var informativeText: String = ""
    open var alertStyle: Style = .warning
    private var buttons: [String] = []
    open func addButton(withTitle title: String) -> NSButton {
        buttons.append(title)
        return NSButton()
    }
    /// The Add button is the victim confirming the sheet. The sheet's text is recorded first.
    open func beginSheetModal(for window: NSWindow, completionHandler handler: ((NSApplication.ModalResponse) -> Void)? = nil) {
        ShimLog.recordSheet(informativeText)
        handler?(.alertFirstButtonReturn)
    }
    open func runModal() -> NSApplication.ModalResponse {
        ShimLog.recordModal(informativeText.isEmpty ? messageText : informativeText)
        return .alertFirstButtonReturn
    }
}

open class NSSavePanel: NSObject {
    open var nameFieldStringValue: String = ""
    open var directoryURL: URL?
    open var canCreateDirectories: Bool = false
    open var title: String = ""
    open var prompt: String = ""
    open var isExtensionHidden: Bool = false
    open var allowedContentTypes: [UTType] = []
    open var accessoryView: NSView?
    open var url: URL?
    open func beginSheetModal(for window: NSWindow, completionHandler: ((NSApplication.ModalResponse) -> Void)? = nil) {}
    open func runModal() -> NSApplication.ModalResponse { .cancel }
}

open class NSOpenPanel: NSSavePanel {
    open var allowsMultipleSelection: Bool = false
    open var canChooseDirectories: Bool = false
    open var canChooseFiles: Bool = false
    open var urls: [URL] = []
}

open class NSSound: NSObject {
    open class func beep() {}
}

open class NSWorkspace: NSObject {
    public static let shared = NSWorkspace()
    open func open(_ url: URL) -> Bool { false }
}
