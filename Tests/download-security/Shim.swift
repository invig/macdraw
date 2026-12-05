import Foundation
import FoundationNetworking

/// Stand-ins for the AppKit and WebKit types the editor touches.
/// The download tests compile the app sources against these types and call the real methods.
/// `NSSavePanel.url` returns a different path on the second read so a check that looks the
/// destination up again, then deletes that later path, still fails.

enum MacDrawNotifications {
    static func observe(_ observer: Any) {}
}

enum SavePanelTestHook {
    static var response: NSApplication.ModalResponse = .OK
    static var swapOnSecondRead = true
    static var secondURL: URL?
    static var nameAtDecision: String?
}

enum NSApplication {
    struct ModalResponse: Equatable {
        let raw: Int
        static let OK = ModalResponse(raw: 1)
        static let cancel = ModalResponse(raw: 0)
        static let alertFirstButtonReturn = ModalResponse(raw: 1)
    }
}

struct Selector: Equatable {
    let value: String
    init(_ value: String) { self.value = value }
}

struct UTType: Equatable {
    let identifier: String
    static let png = UTType(identifier: "public.png")
    static let svg = UTType(identifier: "public.svg-image")
    init(identifier: String) { self.identifier = identifier }
    init?(filenameExtension: String) {
        if filenameExtension.isEmpty { return nil }
        identifier = filenameExtension
    }
    var preferredMIMEType: String? { nil }
}

class NSSound {
    static func beep() {}
}

class NSWorkspace {
    static let shared = NSWorkspace()
    func open(_ url: URL) -> Bool { true }
    func activateFileViewerSelecting(_ urls: [URL]) {}
}

class NSWindow: NSObject {
    enum TabbingMode { case preferred, automatic, disallowed }
    var contentViewController: NSViewController?
    var minSize = NSSize(width: 0, height: 0)
    var tabbingMode: TabbingMode = .preferred
    init(contentViewController: NSViewController?) {
        self.contentViewController = contentViewController
        super.init()
    }
    func setContentSize(_ size: NSSize) {}
    func center() {}
    func makeFirstResponder(_ responder: NSView?) -> Bool { true }
}

class NSWindowController: NSObject {
    var window: NSWindow?
    var shouldCascadeWindows = false
    init(window: NSWindow?) { self.window = window }
}

class NSDocument: NSObject {
    enum ChangeType { case changeDone, changeCleared }
    class var autosavesInPlace: Bool { false }
    var fileURL: URL?
    var displayName: String { fileURL?.deletingPathExtension().lastPathComponent ?? "Drawing" }
    func addWindowController(_ controller: NSWindowController) {}
    func makeWindowControllers() {}
    func read(from data: Data, ofType typeName: String) throws {}
    func data(ofType typeName: String) throws -> Data { Data() }
    func save(_ sender: Any?) {}
    func saveAs(_ sender: Any?) {}
    func duplicate(_ sender: Any?) {}
    func canClose(withDelegate delegate: Any, shouldClose shouldCloseSelector: Selector?,
                  contextInfo: UnsafeMutableRawPointer?) {}
    func updateChangeCount(_ change: ChangeType) {}
}

class NSView: NSObject {
    var window: NSWindow?
    var frame = NSRect.zero
    var fittingSize: NSSize { NSSize(width: 10, height: 10) }
    var translatesAutoresizingMaskIntoConstraints = false
    var isEnabled = true
    var topAnchor = NSLayoutAnchor()
    var bottomAnchor = NSLayoutAnchor()
    var centerXAnchor = NSLayoutAnchor()
    var leadingAnchor = NSLayoutAnchor()
    func addSubview(_ view: NSView) {}
}

class NSLayoutAnchor {
    func constraint(equalTo other: NSLayoutAnchor, constant: CGFloat = 0) -> NSLayoutConstraint { NSLayoutConstraint() }
    func constraint(greaterThanOrEqualTo other: NSLayoutAnchor, constant: CGFloat = 0) -> NSLayoutConstraint { NSLayoutConstraint() }
}

class NSLayoutConstraint: NSObject {
    static func activate(_ constraints: [NSLayoutConstraint]) {}
}

class NSViewController: NSObject {
    private var storedView: NSView?
    var view: NSView {
        get {
            if storedView == nil { loadView() }
            return storedView!
        }
        set { storedView = newValue }
    }
    init(nibName: String?, bundle: Bundle?) {}
    func loadView() { storedView = NSView() }
    func viewDidLoad() {}
    func viewDidAppear() {}
    func presentError(_ error: Error) {}
}

enum NSControl {
    enum StateValue { case on, off }
}

class NSButton: NSView {
    var state: NSControl.StateValue = .off
    init(checkboxWithTitle title: String, target: Any?, action: Selector?) { super.init() }
}

class NSPopUpButton: NSView {
    var target: AnyObject?
    var action: Selector?
    var indexOfSelectedItem = 0
    func addItems(withTitles titles: [String]) {}
    func selectItem(at index: Int) { indexOfSelectedItem = index }
}

enum NSTextAlignment { case left, right, center }

class NSTextField: NSView {
    var alignment: NSTextAlignment = .left
    init(labelWithString string: String) { super.init() }
}

class NSGridColumn {
    enum Placement { case trailing, leading, center }
    var xPlacement: Placement = .leading
}

class NSGridCell {
    static var emptyContentView: NSView { NSView() }
}

class NSGridView: NSView {
    var rowSpacing: CGFloat = 0
    var columnSpacing: CGFloat = 0
    init(views: [[NSView]]) { super.init() }
    func column(at index: Int) -> NSGridColumn { NSGridColumn() }
}

class NSSavePanel: NSObject {
    var nameFieldStringValue = ""
    var directoryURL: URL?
    var canCreateDirectories = false
    var title = ""
    var prompt = ""
    var isExtensionHidden = false
    var allowedContentTypes: [UTType] = []
    var accessoryView: NSView?
    private var reads = 0
    var url: URL? {
        reads += 1
        let directory = directoryURL ?? URL(fileURLWithPath: NSTemporaryDirectory())
        if reads == 1 { SavePanelTestHook.nameAtDecision = nameFieldStringValue }
        if reads >= 2, SavePanelTestHook.swapOnSecondRead, let second = SavePanelTestHook.secondURL {
            return second
        }
        return directory.appendingPathComponent(nameFieldStringValue)
    }
    func beginSheetModal(for window: NSWindow, completionHandler: @escaping (NSApplication.ModalResponse) -> Void) {
        completionHandler(SavePanelTestHook.response)
    }
    func runModal() -> NSApplication.ModalResponse { SavePanelTestHook.response }
}

class NSOpenPanel: NSSavePanel {
    var allowsMultipleSelection = false
    var canChooseDirectories = false
    var canChooseFiles = true
    var urls: [URL] { [] }
}

class NSAlert: NSObject {
    var messageText = ""
    var informativeText = ""
    init(error: Error) {}
    override init() { super.init() }
    func addButton(withTitle title: String) {}
    func beginSheetModal(for window: NSWindow, completionHandler: ((NSApplication.ModalResponse) -> Void)? = nil) {
        completionHandler?(SavePanelTestHook.response)
    }
    func runModal() -> NSApplication.ModalResponse { SavePanelTestHook.response }
}

class NSMenuItem: NSObject {
    var action: Selector?
    var tag = 0
}

protocol NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool
}

protocol WKURLSchemeHandler: AnyObject {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask)
    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask)
}

class WKURLSchemeTask: NSObject {
    var request = URLRequest(url: URL(string: "macdraw://app/")!)
    func didReceive(_ response: URLResponse) {}
    func didReceive(_ data: Data) {}
    func didFinish() {}
}

class WKUserContentController: NSObject {
    func add(_ scriptMessageHandler: WKScriptMessageHandler, name: String) {}
}

class WKWebViewConfiguration: NSObject {
    let userContentController = WKUserContentController()
    func setURLSchemeHandler(_ handler: WKURLSchemeHandler, forURLScheme scheme: String) {}
}

struct WKContentWorld {
    static let page = WKContentWorld()
}

class WKFrameInfo: NSObject {
    var isMainFrame = false
    var request = URLRequest(url: URL(string: "about:blank")!)
}

class WKWindowFeatures: NSObject {}

class WKOpenPanelParameters: NSObject {
    var allowsMultipleSelection = false
    var allowsDirectories = false
}

class WKScriptMessage: NSObject {
    var body: Any = [:]
}

protocol WKScriptMessageHandler: AnyObject {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage)
}

protocol WKNavigationDelegate: AnyObject {}
protocol WKUIDelegate: AnyObject {}
protocol WKDownloadDelegate: AnyObject {}

enum WKNavigationActionPolicy { case cancel, allow, download }
enum WKNavigationResponsePolicy { case cancel, allow, download }

class WKNavigationAction: NSObject {
    var shouldPerformDownload = false
    var request = URLRequest(url: URL(string: "about:blank")!)
    var sourceFrame = WKFrameInfo()
    var targetFrame: WKFrameInfo?
}

class WKNavigationResponse: NSObject {
    var canShowMIMEType = true
    var isForMainFrame = true
    var response = URLResponse(url: URL(string: "about:blank")!, mimeType: nil, expectedContentLength: 0, textEncodingName: nil)
}

class WKDownload: NSObject {
    weak var delegate: WKDownloadDelegate?
    var originalRequest: URLRequest?
}

class WKWebView: NSView {
    var navigationDelegate: WKNavigationDelegate?
    var uiDelegate: WKUIDelegate?
    var allowsMagnification = false
    var configuration: WKWebViewConfiguration
    init(frame: NSRect, configuration: WKWebViewConfiguration) {
        self.configuration = configuration
        super.init()
    }
    func load(_ request: URLRequest) {}
    func callAsyncJavaScript(_ functionBody: String,
                             arguments: [String: Any] = [:],
                             in frame: WKFrameInfo?,
                             in contentWorld: WKContentWorld,
                             completionHandler: ((Result<Any, Error>) -> Void)? = nil) {}
}
