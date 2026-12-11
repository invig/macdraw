@_exported import AppKit

public protocol WKURLSchemeHandler: AnyObject {}
public protocol WKScriptMessageHandler: AnyObject {}
public protocol WKNavigationDelegate: AnyObject {}
public protocol WKUIDelegate: AnyObject {}
public protocol WKDownloadDelegate: AnyObject {}

public enum WKNavigationActionPolicy { case allow, cancel, download }
public enum WKNavigationResponsePolicy { case allow, cancel, download }

open class WKNavigationAction: NSObject {
    open var request: URLRequest = URLRequest(url: URL(string: "about:blank")!)
    open var shouldPerformDownload: Bool = false
}

open class WKNavigationResponse: NSObject {
    open var canShowMIMEType: Bool = true
}

open class WKDownload: NSObject {}
open class WKFrameInfo: NSObject {}
open class WKWindowFeatures: NSObject {}
open class WKOpenPanelParameters: NSObject {
    open var allowsMultipleSelection: Bool = false
    open var allowsDirectories: Bool = false
}

open class WKContentWorld: NSObject {
    public static let page = WKContentWorld()
}

open class WKUserContentController: NSObject {
    open func add(_ scriptMessageHandler: WKScriptMessageHandler, name: String) {}
}

open class WKScriptMessage: NSObject {
    open var body: Any = [:]
}

public protocol WKURLSchemeTask: AnyObject {
    var request: URLRequest { get }
    func didReceive(_ response: URLResponse)
    func didReceive(_ data: Data)
    func didFinish()
}

open class WKWebViewConfiguration: NSObject {
    public let userContentController = WKUserContentController()
    open func setURLSchemeHandler(_ urlSchemeHandler: WKURLSchemeHandler?, forURLScheme urlScheme: String) {}
}

open class WKWebView: NSView {
    open var configuration: WKWebViewConfiguration
    open weak var navigationDelegate: WKNavigationDelegate?
    open weak var uiDelegate: WKUIDelegate?
    open var allowsMagnification: Bool = false
    public init(frame: NSRect, configuration: WKWebViewConfiguration) {
        self.configuration = configuration
        super.init(frame: frame)
    }
    open func load(_ request: URLRequest) {}
    /// Stands in for the web process. Records the call, then resumes the native completion
    /// so a "ready" load marks the editor ready and an import finishes.
    open func callAsyncJavaScript(
        _ functionBody: String,
        arguments: [String: Any] = [:],
        in frame: WKFrameInfo?,
        in contentWorld: WKContentWorld,
        completionHandler: ((Result<Any, Error>) -> Void)? = nil
    ) {
        ShimLog.recordScript(functionBody, arguments)
        completionHandler?(.success("ok" as Any))
    }
}
