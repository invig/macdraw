import AppKit

/// Handles the links libraries.excalidraw.com sends back after "Add to Excalidraw":
///   macdraw://app/index.html#addLibrary=<library URL>&token=<token>
/// Fetches the library and hands it to the frontmost editor, which asks before adding it.
enum LibraryImporter {
    private static let maxBytes = 25 * 1024 * 1024

    @MainActor
    static func handle(_ url: URL) {
        NSApp.activate()
        guard url.scheme == BundleSchemeHandler.scheme,
              let fragment = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedFragment else { return }
        var params = URLComponents()
        params.percentEncodedQuery = fragment
        guard let source = params.queryItems?.first(where: { $0.name == "addLibrary" })?.value else { return }

        guard let requested = URL(string: source), let libraryURL = allowedURL(requested) else {
            return showError("This library link isn't from the Excalidraw library site, so it wasn't opened.\n\n\(source)")
        }

        Task { @MainActor in
            do {
                let json = try await fetchLibrary(libraryURL)
                let name = libraryURL.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "-", with: " ")
                targetEditor()?.importLibrary(json, name: name)
            } catch is DisallowedRedirect {
                showError("This library link leads away from the Excalidraw library site, so it wasn't added.\n\n\(source)")
            } catch {
                showError("Couldn't download the library.\n\n\(error.localizedDescription)")
            }
        }
    }

    /// Same sources Excalidraw itself accepts by default: excalidraw.com, or files on the
    /// published branch of the libraries repository. Returns the URL to fetch, with dot segments
    /// resolved, so the request is for exactly the path that was checked; nil if not allowed.
    static func allowedURL(_ url: URL) -> URL? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", parts.user == nil, parts.password == nil,
              parts.port == nil || parts.port == 443,
              let host = parts.host?.lowercased(), !host.isEmpty else { return nil }
        var segments: [String] = []
        for segment in parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false) {
            guard let decoded = segment.removingPercentEncoding,
                  !decoded.contains("/"), !decoded.contains("\\") else { return nil }
            switch decoded {
            case "", ".": continue
            case "..": if !segments.isEmpty { segments.removeLast() }
            default: segments.append(String(segment))
            }
        }
        let fromExcalidraw = host == "excalidraw.com" || host.hasSuffix(".excalidraw.com")
        let fromLibraries = host == "raw.githubusercontent.com" && segments.count > 3
            && segments[0] == "excalidraw" && segments[1] == "excalidraw-libraries" && segments[2] == "main"
        guard fromExcalidraw || fromLibraries else { return nil }

        var resolved = URLComponents()
        resolved.scheme = "https"
        resolved.host = host
        resolved.percentEncodedPath = "/" + segments.joined(separator: "/")
        if fromExcalidraw { resolved.percentEncodedQuery = parts.percentEncodedQuery }
        return resolved.url
    }

    private struct DisallowedRedirect: Error {}

    /// Only follows a redirect to a URL that passes the same check, already in resolved form.
    private final class RedirectCheck: NSObject, URLSessionTaskDelegate {
        private let lock = NSLock()
        private var _refused = false
        var refused: Bool { lock.lock(); defer { lock.unlock() }; return _refused }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            guard let target = request.url, allowedURL(target)?.absoluteString == target.absoluteString else {
                lock.lock(); _refused = true; lock.unlock()
                return completionHandler(nil)
            }
            completionHandler(request)
        }
    }

    private static func fetchLibrary(_ url: URL) async throws -> String {
        let redirects = RedirectCheck()
        let session = URLSession(configuration: .ephemeral, delegate: redirects, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch where redirects.refused {
            throw DisallowedRedirect()
        }
        guard !redirects.refused, let final = response.url,
              allowedURL(final)?.absoluteString == final.absoluteString else { throw DisallowedRedirect() }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSLocalizedDescriptionKey: "The server returned an error."])
        }
        guard data.count <= maxBytes,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["type"] as? String == "excalidrawlib" else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: "That file isn't an Excalidraw library."])
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Frontmost drawing window, or a new untitled one.
    @MainActor
    private static func targetEditor() -> EditorViewController? {
        let frontmost = NSApp.orderedWindows.lazy
            .compactMap { $0.windowController?.document as? ExcalidrawDocument }.first
        if let doc = frontmost ?? NSDocumentController.shared.documents.first as? ExcalidrawDocument, let editor = doc.editor {
            editor.view.window?.makeKeyAndOrderFront(nil)
            return editor
        }
        let doc = try? NSDocumentController.shared.openUntitledDocumentAndDisplay(true) as? ExcalidrawDocument
        return doc?.editor
    }

    @MainActor
    private static func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Add Library"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
}
