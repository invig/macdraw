@_exported import Foundation
@_exported import FoundationNetworking
@_exported import AppKit

/// Retains string arguments the way WKWebView serializes them into the
/// web-content process before running the function body.
public enum JavaScriptCapture {
    public struct Call {
        public var body: String
        public var strings: [String: String]
    }

    public static var calls: [Call] = []
    public static func reset() { calls.removeAll() }
    public static var maxStringArgument: Int {
        calls.flatMap { $0.strings.values.map(\.utf8.count) }.max() ?? 0
    }

    public static func record(body: String, arguments: [String: Any]) {
        var strings: [String: String] = [:]
        for (key, value) in arguments {
            if let string = value as? String {
                strings[key] = string
            }
        }
        calls.append(Call(body: body, strings: strings))
    }
}

public class WKNavigation {}
public class WKFrameInfo {}
public class WKContentWorld {
    public static let page = WKContentWorld()
}

public protocol WKURLSchemeTask: AnyObject {
    var request: URLRequest { get }
    func didReceive(_ response: URLResponse)
    func didReceive(_ data: Data)
    func didFinish()
}

public protocol WKURLSchemeHandler: AnyObject {
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask)
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask)
}

public protocol WKNavigationDelegate: AnyObject {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!)
}

extension WKNavigationDelegate {
    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {}
}

public class WKWebViewConfiguration {
    public init() {}
    public func setURLSchemeHandler(_ urlSchemeHandler: WKURLSchemeHandler?, forURLScheme urlScheme: String) {}
}

open class WKWebView: NSObject {
    open weak var navigationDelegate: WKNavigationDelegate?
    public init(frame: CGRect, configuration: WKWebViewConfiguration) {}

    @discardableResult
    open func load(_ request: URLRequest) -> WKNavigation? {
        let delegate = navigationDelegate
        let navigation = WKNavigation()
        Task { @MainActor in
            delegate?.webView(self, didFinish: navigation)
        }
        return navigation
    }

    @MainActor
    open func callAsyncJavaScript(
        _ functionBody: String,
        arguments: [String: Any],
        in frame: WKFrameInfo?,
        contentWorld: WKContentWorld
    ) async throws -> Any? {
        JavaScriptCapture.record(body: functionBody, arguments: arguments)
        return nil
    }
}
