import Foundation
import FoundationNetworking
import AppKit
import UniformTypeIdentifiers

@_exported import Foundation
@_exported import FoundationNetworking

public class WKNavigation: NSObject {}

public class WKContentWorld: NSObject {
    public static let page = WKContentWorld()
}

open class WKSecurityOrigin: NSObject {
    public var host: String = ""
    public var port: Int = 0
    public var `protocol`: String = ""
}

open class WKFrameInfo: NSObject {
    private var _isMainFrame = false
    private var _request = URLRequest(url: URL(string: "about:blank")!)
    open var isMainFrame: Bool {
        get { _isMainFrame }
        set { _isMainFrame = newValue }
    }
    open var request: URLRequest {
        get { _request }
        set { _request = newValue }
    }
    open var securityOrigin: WKSecurityOrigin = WKSecurityOrigin()
}

open class WKWebViewConfiguration: NSObject {
    public let userContentController = WKUserContentController()
    public func setURLSchemeHandler(_ handler: WKURLSchemeHandler?, forURLScheme scheme: String) {}
}

public protocol WKURLSchemeHandler: NSObjectProtocol {
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask)
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask)
}

public protocol WKURLSchemeTask: NSObjectProtocol {
    var request: URLRequest { get }
    func didReceive(_ response: URLResponse)
    func didReceive(_ data: Data)
    func didFinish()
}

public protocol WKScriptMessageHandler: NSObjectProtocol {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage)
}

open class WKUserContentController: NSObject {
    public func add(_ scriptMessageHandler: WKScriptMessageHandler, name: String) {}
}

open class WKScriptMessage: NSObject {
    open var body: Any = [:]
    open var name: String = ""
    open var frameInfo: WKFrameInfo = WKFrameInfo()
}

open class WKNavigationAction: NSObject {
    open var request: URLRequest = URLRequest(url: URL(string: "about:blank")!)
    open var shouldPerformDownload: Bool = false
}

public enum WKNavigationActionPolicy { case allow, cancel, download }

open class WKNavigationResponse: NSObject {
    open var canShowMIMEType: Bool = true
}

public enum WKNavigationResponsePolicy { case allow, cancel, download }

open class WKDownload: NSObject {
    open var delegate: WKDownloadDelegate?
}

public protocol WKDownloadDelegate: NSObjectProtocol {}

public protocol WKNavigationDelegate: NSObjectProtocol {}

public protocol WKUIDelegate: NSObjectProtocol {}

open class WKOpenPanelParameters: NSObject {
    open var allowsMultipleSelection: Bool = false
    open var allowsDirectories: Bool = false
}

open class WKWebView: NSView {
    public init(frame: NSRect, configuration: WKWebViewConfiguration) { super.init(frame: frame) }
    open var navigationDelegate: WKNavigationDelegate?
    open var uiDelegate: WKUIDelegate?
    open var allowsMagnification: Bool = false
    open var isInspectable: Bool = false
    open var url: URL?
    open func load(_ request: URLRequest) -> WKNavigation? {
        url = request.url
        return WKNavigation()
    }
    open func callAsyncJavaScript(
        _ functionBody: String,
        arguments: [String: Any] = [:],
        in frame: WKFrameInfo? = nil,
        in contentWorld: WKContentWorld,
        completionHandler: ((Result<Any, Error>) -> Void)? = nil
    ) {
        completionHandler?(.success(""))
    }
}

open class WKWindowFeatures: NSObject {}
