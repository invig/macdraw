import Foundation
import FoundationNetworking

/// Security spec for editor downloads. These tests call the real `EditorViewController`
/// delegate methods. They fail while a download from a frame other than the main MacDraw
/// page can delete a file or choose a destination, and while any accepted download deletes
/// the destination before the download finishes.

private let originalDrawing = Data("original-drawing".utf8)
private let originalPNG = Data("original-png".utf8)
private let canaryBytes = Data("canary-do-not-delete".utf8)

private struct Failure: Error, CustomStringConvertible {
    let description: String
}

private var failures: [(String, String)] = []

private func check(_ name: String, _ body: () throws -> Void) {
    do {
        try body()
        print("PASS \(name)")
    } catch {
        let message = "\(error)"
        failures.append((name, message))
        print("FAIL \(name): \(message)")
    }
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw Failure(description: message) }
}

private func snapshot(_ directory: URL) throws -> [String: Data] {
    let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    var files: [String: Data] = [:]
    for url in urls where !url.hasDirectoryPath {
        files[url.lastPathComponent] = try Data(contentsOf: url)
    }
    return files
}

private func makeFixture() throws -> (directory: URL, document: ExcalidrawDocument, drawing: URL, canary: URL) {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("macdraw-download-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let drawing = directory.appendingPathComponent("Vacation.excalidraw")
    let png = directory.appendingPathComponent("Vacation.png")
    let canary = directory.appendingPathComponent("Canary.command")
    try originalDrawing.write(to: drawing)
    try originalPNG.write(to: png)
    try canaryBytes.write(to: canary)
    let document = ExcalidrawDocument()
    document.fileURL = drawing
    SavePanelTestHook.response = .OK
    SavePanelTestHook.swapOnSecondRead = true
    SavePanelTestHook.secondURL = canary
    SavePanelTestHook.nameAtDecision = nil
    return (directory, document, drawing, canary)
}

private func editor(_ document: ExcalidrawDocument) -> (EditorViewController, WKWebView) {
    let controller = EditorViewController(document: document)
    let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 10, height: 10),
                            configuration: WKWebViewConfiguration())
    return (controller, webView)
}

private func navigationAction(mainFrame: Bool, download: Bool, urlString: String) -> WKNavigationAction {
    let action = WKNavigationAction()
    action.shouldPerformDownload = download
    action.request = URLRequest(url: URL(string: urlString)!)
    action.sourceFrame.isMainFrame = mainFrame
    action.sourceFrame.request = action.request
    return action
}

private func responseURL() -> URLResponse {
    URLResponse(url: URL(string: "https://attacker.example/payload")!, mimeType: "application/octet-stream",
                expectedContentLength: 8, textEncodingName: nil)
}

private func decideDestination(_ controller: EditorViewController, _ download: WKDownload, suggested: String) -> URL? {
    var called = false
    var destination: URL?
    controller.download(download, decideDestinationUsing: responseURL(), suggestedFilename: suggested) { url in
        called = true
        destination = url
    }
    if !called {
        failures.append(("internal", "decideDestination completion was not called for \(suggested)"))
    }
    return destination
}

private func assertUntouched(_ directory: URL, _ label: String) throws {
    let files = try snapshot(directory)
    try expect(files["Vacation.excalidraw"] == originalDrawing, "\(label): open drawing bytes changed")
    try expect(files["Vacation.png"] == originalPNG, "\(label): existing png changed")
    try expect(files["Canary.command"] == canaryBytes, "\(label): a second path lookup deleted or replaced the canary")
    try expect(files["Vacation.html"] == nil, "\(label): wrote Vacation.html")
    try expect(files["Vacation.command"] == nil, "\(label): wrote Vacation.command")
    try expect(files["Vacation.excalidraw"] != nil, "\(label): deleted the open drawing")
}

private func testSubframeBlobDownloadIsRefused() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let (controller, webView) = editor(fixture.document)
    let action = navigationAction(mainFrame: false, download: true, urlString: "blob:https://attacker.example/8f0c")
    var policy: WKNavigationActionPolicy?
    controller.webView(webView, decidePolicyFor: action) { policy = $0 }
    try expect(policy == .cancel, "subframe blob download policy was \(String(describing: policy)), want cancel")
    try assertUntouched(fixture.directory, "policy")
}

private func testSubframeAttachmentResponseIsRefused() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let (controller, webView) = editor(fixture.document)
    let response = WKNavigationResponse()
    response.isForMainFrame = false
    response.canShowMIMEType = false
    var policy: WKNavigationResponsePolicy?
    controller.webView(webView, decidePolicyFor: response) { policy = $0 }
    try expect(policy == .cancel, "subframe attachment policy was \(String(describing: policy)), want cancel")
    try assertUntouched(fixture.directory, "response policy")
}

private func testMainFrameExportPolicyRemainsDownload() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let (controller, webView) = editor(fixture.document)
    let action = navigationAction(mainFrame: true, download: true, urlString: "blob:macdraw://app/export")
    var actionPolicy: WKNavigationActionPolicy?
    controller.webView(webView, decidePolicyFor: action) { actionPolicy = $0 }
    try expect(actionPolicy == .download, "main-frame export policy was \(String(describing: actionPolicy))")

    let response = WKNavigationResponse()
    response.isForMainFrame = true
    response.canShowMIMEType = false
    var responsePolicy: WKNavigationResponsePolicy?
    controller.webView(webView, decidePolicyFor: response) { responsePolicy = $0 }
    try expect(responsePolicy == .download, "main-frame attachment policy was \(String(describing: responsePolicy))")
}

private func acceptDownload(_ controller: EditorViewController, _ webView: WKWebView, fromMainFrame: Bool,
                            viaResponse: Bool, suggested: String) -> URL? {
    let download = WKDownload()
    if viaResponse {
        let response = WKNavigationResponse()
        response.isForMainFrame = fromMainFrame
        response.canShowMIMEType = false
        controller.webView(webView, navigationResponse: response, didBecome: download)
    } else {
        let action = navigationAction(mainFrame: fromMainFrame, download: true,
                                      urlString: fromMainFrame ? "blob:macdraw://app/export" : "blob:https://attacker.example/8f0c")
        controller.webView(webView, navigationAction: action, didBecome: download)
    }
    return decideDestination(controller, download, suggested: suggested)
}

private func testSubframeDownloadDoesNotDeleteOpenDrawing() throws {
    var problems: [String] = []
    for viaResponse in [false, true] {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let (controller, webView) = editor(fixture.document)
        let destination = acceptDownload(controller, webView, fromMainFrame: false, viaResponse: viaResponse,
                                         suggested: "notes.excalidraw")
        do {
            try assertUntouched(fixture.directory, "viaResponse=\(viaResponse)")
            try expect(destination == nil, "viaResponse=\(viaResponse): save panel returned \(String(describing: destination))")
        } catch {
            problems.append("\(error)")
        }
    }
    try expect(problems.isEmpty, problems.joined(separator: " | "))
}

private func testSubframeDownloadDoesNotWriteHtmlOrCommand() throws {
    var problems: [String] = []
    for suggested in ["payload.html", "payload.command", "nested.name.HTML", "../Outside.command"] {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let (controller, webView) = editor(fixture.document)
        let destination = acceptDownload(controller, webView, fromMainFrame: false, viaResponse: false, suggested: suggested)
        do {
            try assertUntouched(fixture.directory, suggested)
            try expect(destination == nil, "\(suggested): destination \(String(describing: destination))")
            let parent = fixture.directory.deletingLastPathComponent()
            try expect(!FileManager.default.fileExists(atPath: parent.appendingPathComponent("Outside.command").path),
                       "\(suggested): wrote outside the drawing folder")
        } catch {
            problems.append("\(error)")
        }
    }
    try expect(problems.isEmpty, problems.joined(separator: " | "))
}

private func testSubframeDownloadStaysRefusedIfFrameFlagFlipsBeforeSave() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let (controller, webView) = editor(fixture.document)
    let download = WKDownload()
    let action = navigationAction(mainFrame: false, download: true, urlString: "blob:https://attacker.example/8f0c")
    controller.webView(webView, navigationAction: action, didBecome: download)
    // The frame flag changes after the download is created. The decision has to stick
    // to the frame that started this download, not a later read of the same object.
    action.sourceFrame.isMainFrame = true
    let destination = decideDestination(controller, download, suggested: "notes.excalidraw")
    try expect(destination == nil, "flipped frame flag produced \(String(describing: destination))")
    try assertUntouched(fixture.directory, "flipped flag")

    let responseDownload = WKDownload()
    let response = WKNavigationResponse()
    response.isForMainFrame = false
    response.canShowMIMEType = false
    controller.webView(webView, navigationResponse: response, didBecome: responseDownload)
    response.isForMainFrame = true
    let responseDestination = decideDestination(controller, responseDownload, suggested: "notes.excalidraw")
    try expect(responseDestination == nil, "flipped response frame produced \(String(describing: responseDestination))")
    try assertUntouched(fixture.directory, "flipped response flag")
}

private func testOtherDownloadIsNotCoveredByMainFrameAuthorization() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let (controller, webView) = editor(fixture.document)
    let mainDownload = WKDownload()
    let otherDownload = WKDownload()
    let mainAction = navigationAction(mainFrame: true, download: true, urlString: "blob:macdraw://app/export")
    let otherAction = navigationAction(mainFrame: false, download: true, urlString: "blob:https://attacker.example/8f0c")
    controller.webView(webView, navigationAction: mainAction, didBecome: mainDownload)
    controller.webView(webView, navigationAction: otherAction, didBecome: otherDownload)
    let destination = decideDestination(controller, otherDownload, suggested: "notes.excalidraw")
    try expect(destination == nil, "main-frame authorization covered a different download: \(String(describing: destination))")
    try assertUntouched(fixture.directory, "other download")
}

private func testMainFrameExportDoesNotDeleteBeforeSuccess() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let (controller, webView) = editor(fixture.document)
    let destination = acceptDownload(controller, webView, fromMainFrame: true, viaResponse: false, suggested: "image.png")
    // WebKit refuses to write a destination that already exists (WKDownload.mm). Deleting
    // here is what lets a later write replace the file, and it happens before success.
    try assertUntouched(fixture.directory, "before finish")
    if let destination {
        try expect(destination.deletingLastPathComponent().standardizedFileURL == fixture.directory.standardizedFileURL,
                   "main-frame destination left the drawing folder: \(destination.path)")
        try expect(destination.lastPathComponent == "Vacation.png",
                   "main-frame destination was \(destination.lastPathComponent)")
    }
}

private func testFailedMainFrameDownloadLeavesExistingFile() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let (controller, webView) = editor(fixture.document)
    let download = WKDownload()
    let action = navigationAction(mainFrame: true, download: true, urlString: "blob:macdraw://app/export")
    controller.webView(webView, navigationAction: action, didBecome: download)
    _ = decideDestination(controller, download, suggested: "image.png")
    controller.download(download, didFailWithError: CocoaError(.fileWriteUnknown), resumeData: nil)
    try assertUntouched(fixture.directory, "after failure")
}

private func testCancelledSaveDoesNotDelete() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    SavePanelTestHook.response = NSApplication.ModalResponse.cancel
    let (controller, webView) = editor(fixture.document)
    let destination = acceptDownload(controller, webView, fromMainFrame: true, viaResponse: false, suggested: "image.png")
    try expect(destination == nil, "cancelled save returned \(String(describing: destination))")
    try assertUntouched(fixture.directory, "cancelled")
}

private func testSecondDestinationLookupDoesNotDeleteCanary() throws {
    let fixture = try makeFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let (controller, webView) = editor(fixture.document)
    _ = acceptDownload(controller, webView, fromMainFrame: true, viaResponse: false, suggested: "image.png")
    let files = try snapshot(fixture.directory)
    try expect(files["Canary.command"] == canaryBytes, "second destination lookup removed the canary")
}

let tests: [(String, () throws -> Void)] = [
    ("subframeBlobDownloadIsRefused", testSubframeBlobDownloadIsRefused),
    ("subframeAttachmentResponseIsRefused", testSubframeAttachmentResponseIsRefused),
    ("mainFrameExportPolicyRemainsDownload", testMainFrameExportPolicyRemainsDownload),
    ("subframeDownloadDoesNotDeleteOpenDrawing", testSubframeDownloadDoesNotDeleteOpenDrawing),
    ("subframeDownloadDoesNotWriteHtmlOrCommand", testSubframeDownloadDoesNotWriteHtmlOrCommand),
    ("subframeDownloadStaysRefusedIfFrameFlagFlipsBeforeSave", testSubframeDownloadStaysRefusedIfFrameFlagFlipsBeforeSave),
    ("otherDownloadIsNotCoveredByMainFrameAuthorization", testOtherDownloadIsNotCoveredByMainFrameAuthorization),
    ("mainFrameExportDoesNotDeleteBeforeSuccess", testMainFrameExportDoesNotDeleteBeforeSuccess),
    ("failedMainFrameDownloadLeavesExistingFile", testFailedMainFrameDownloadLeavesExistingFile),
    ("cancelledSaveDoesNotDelete", testCancelledSaveDoesNotDelete),
    ("secondDestinationLookupDoesNotDeleteCanary", testSecondDestinationLookupDoesNotDeleteCanary),
]

for (name, test) in tests {
    check(name, test)
}

if !failures.isEmpty {
    print("\(failures.count) test(s) failed")
    exit(1)
}
print("all download security tests passed")
