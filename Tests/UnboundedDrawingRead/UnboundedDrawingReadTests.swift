import AppKit
import Foundation
import QuickLookThumbnailing
import QuickLookUI
import WebKit

/// Editor surface ExcalidrawDocument names. Document reading does not call it
/// unless an editor is already attached; these tests leave `editor` nil.
final class EditorViewController: NSViewController {
    init(document: ExcalidrawDocument) { super.init(nibName: nil, bundle: nil) }
    var isReady: Bool { false }
    func reloadFromDocument() {}
    func serialize(_ completion: @escaping (String?) -> Void) { completion(nil) }
}

/// Drawings larger than this must not be read, retained, or handed to the web view.
/// Thumbnail, preview, scene render, and document open all share the limit.
enum DrawingBudget {
    static let maximumBytes = 1_048_576
}

private let documentType = "com.excalidraw.scene"
private let readSlack = 16_384
private let liedSize = 32

private struct CaseFailure: Error, CustomStringConvertible {
    var description: String
}

@main
@MainActor
struct UnboundedDrawingReadTests {
    static func main() async {
        var failed = 0
        let tests: [(String, () async throws -> Void)] = [
            ("testSmallDrawingStillReachesTheRenderer", testSmallDrawingStillReachesTheRenderer),
            ("testSmallDocumentStillOpens", testSmallDocumentStillOpens),
            ("testThumbnailDoesNotReadOversizeDrawing", testThumbnailDoesNotReadOversizeDrawing),
            ("testPreviewDoesNotReadOversizeDrawing", testPreviewDoesNotReadOversizeDrawing),
            ("testSceneRendererDoesNotAcceptOversizeScene", testSceneRendererDoesNotAcceptOversizeScene),
            ("testDocumentDataRejectsOversizeScene", testDocumentDataRejectsOversizeScene),
            ("testDocumentOpenDoesNotReadOversizeFile", testDocumentOpenDoesNotReadOversizeFile),
            ("testDocumentRejectsOversizeDataWhenFileURLIsSmall", testDocumentRejectsOversizeDataWhenFileURLIsSmall),
        ]
        for (name, test) in tests {
            JavaScriptCapture.reset()
            do {
                try await test()
                print("PASS \(name)")
            } catch {
                failed += 1
                print("FAIL \(name): \(error)")
            }
        }
        if failed != 0 {
            print("\(failed) test(s) failed")
            exit(1)
        }
    }
}

private func testSmallDrawingStillReachesTheRenderer() async throws {
    let url = try writeDrawing(named: "small.excalidraw", bytes: Data(smallScene.utf8))
    clearSizeLie()
    _ = try await thumbnail(for: url)
    _ = try await preview(for: url)
    let rendered = JavaScriptCapture.calls.compactMap { $0.strings["scene"] }
    try expect(rendered.contains(smallScene), "small drawing was not passed to the renderer: \(rendered)")
    try expect(JavaScriptCapture.maxStringArgument <= DrawingBudget.maximumBytes, "small drawing exceeded the budget")
}

private func testSmallDocumentStillOpens() async throws {
    let url = try writeDrawing(named: "small-doc.excalidraw", bytes: Data(smallScene.utf8))
    clearSizeLie()
    let fromURL = ExcalidrawDocument()
    try fromURL.read(from: url, ofType: documentType)
    try expect(fromURL.sceneJSON == smallScene, "opening a small file did not keep its text")

    let fromData = ExcalidrawDocument()
    try fromData.read(from: Data(smallScene.utf8), ofType: documentType)
    try expect(fromData.sceneJSON == smallScene, "reading small data did not keep its text")
}

private func testThumbnailDoesNotReadOversizeDrawing() async throws {
    let file = try oversizeFile(named: "thumb-oversize.excalidraw")
    let delta = try await bytesReadDuring {
        _ = try await thumbnail(for: file.url)
    }
    try expectWithinBudget(delta, of: file, via: "thumbnail")
    try expect(JavaScriptCapture.maxStringArgument <= DrawingBudget.maximumBytes,
               "thumbnail passed \(JavaScriptCapture.maxStringArgument) bytes into the web view")
}

private func testPreviewDoesNotReadOversizeDrawing() async throws {
    let file = try oversizeFile(named: "preview-oversize.excalidraw")
    let delta = try await bytesReadDuring {
        _ = try await preview(for: file.url)
    }
    try expectWithinBudget(delta, of: file, via: "preview")
    try expect(JavaScriptCapture.maxStringArgument <= DrawingBudget.maximumBytes,
               "preview passed \(JavaScriptCapture.maxStringArgument) bytes into the web view")
}

private func testSceneRendererDoesNotAcceptOversizeScene() async throws {
    clearSizeLie()
    let scene = String(decoding: oversizeJSON(), as: UTF8.self)
    _ = try? await SceneRenderer.shared.renderPNG(sceneJSON: scene, maxPixels: 64)
    try expect(JavaScriptCapture.maxStringArgument <= DrawingBudget.maximumBytes,
               "renderer accepted a \(JavaScriptCapture.maxStringArgument)-byte scene")
}

private func testDocumentDataRejectsOversizeScene() throws {
    clearSizeLie()
    let data = oversizeJSON()
    let document = ExcalidrawDocument()
    let before = residentBytes()
    var threw = false
    do {
        try document.read(from: data, ofType: documentType)
    } catch {
        threw = true
    }
    let growth = residentBytes() - before
    try expect(threw, "document read of \(data.count) bytes did not throw")
    try expect(document.sceneJSON == nil, "oversize document kept \(document.sceneJSON?.utf8.count ?? 0) bytes")
    try expect(growth < data.count / 2,
               "document read retained \(growth) extra bytes of a \(data.count)-byte drawing")
}

private func testDocumentOpenDoesNotReadOversizeFile() async throws {
    let file = try oversizeFile(named: "open-oversize.excalidraw")
    let document = ExcalidrawDocument()
    var threw = false
    let delta = try await bytesReadDuring {
        do {
            try document.read(from: file.url, ofType: documentType)
        } catch {
            threw = true
        }
    }
    try expectWithinBudget(delta, of: file, via: "document open")
    try expect(threw, "opening \(file.bytes)-byte drawing did not throw")
    try expect(document.sceneJSON == nil, "document open kept the oversize scene")
}

private func testDocumentRejectsOversizeDataWhenFileURLIsSmall() throws {
    let small = try writeDrawing(named: "decoy.excalidraw", bytes: Data(smallScene.utf8))
    clearSizeLie()
    let document = ExcalidrawDocument()
    document.fileURL = small
    let data = oversizeJSON()
    try expectThrows("oversize data with a small fileURL") {
        try document.read(from: data, ofType: documentType)
    }
    try expect(document.sceneJSON == nil || (document.sceneJSON?.utf8.count ?? 0) <= DrawingBudget.maximumBytes,
               "document kept the oversize bytes while fileURL pointed at a small file")
}

// MARK: - Helpers

private struct OversizeFile {
    var url: URL
    var bytes: Int
}

private func oversizeFile(named name: String) throws -> OversizeFile {
    let data = oversizeJSON()
    let url = try writeDrawing(named: name, bytes: data)
    try armSizeLie(for: url, actualBytes: data.count)
    return OversizeFile(url: url, bytes: data.count)
}

private func armSizeLie(for url: URL, actualBytes: Int) throws {
    guard let config = ProcessInfo.processInfo.environment["MACDRAW_SIZE_LIE_FILE"] else {
        throw CaseFailure(description: "MACDRAW_SIZE_LIE_FILE is unset; run Tests/UnboundedDrawingRead/run.sh")
    }
    try Data(url.path.utf8).write(to: URL(fileURLWithPath: config))
    let reported = try reportedSize(url)
    try expect(reported == liedSize,
               "size metadata for \(url.path) is \(reported), not the lied \(liedSize); the check-then-read harness is not active")
    let loaded = try Data(contentsOf: url)
    try expect(loaded.count == actualBytes,
               "reading \(url.path) returned \(loaded.count) bytes after a \(reported)-byte stat")
}

private func clearSizeLie() {
    guard let config = ProcessInfo.processInfo.environment["MACDRAW_SIZE_LIE_FILE"] else { return }
    try? Data().write(to: URL(fileURLWithPath: config))
}

private func reportedSize(_ url: URL) throws -> Int {
    let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
    let number = attrs[.size] as? NSNumber
    return number?.intValue ?? -1
}

private func thumbnail(for url: URL) async throws {
    let request = QLFileThumbnailRequest(fileURL: url, maximumSize: CGSize(width: 128, height: 128), scale: 2)
    try await withTimeout("thumbnail") {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            ThumbnailProvider().provideThumbnail(for: request) { _, _ in
                continuation.resume()
            }
        }
    }
}

private func preview(for url: URL) async throws {
    let request = QLFilePreviewRequest(fileURL: url)
    try await withTimeout("preview") {
        _ = try await PreviewProvider().providePreview(for: request)
    }
}

private func withTimeout(_ what: String, _ body: @escaping @MainActor () async throws -> Void) async throws {
    try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask { @MainActor in
            try await body()
        }
        group.addTask {
            try await Task.sleep(nanoseconds: 8_000_000_000)
            throw CaseFailure(description: "\(what) timed out")
        }
        try await group.next()
        group.cancelAll()
    }
}

private func bytesReadDuring(_ body: () async throws -> Void) async throws -> UInt64 {
    let before = try procReadBytes()
    try await body()
    let after = try procReadBytes()
    let overhead = try procReadOverhead()
    if after < before + overhead { return 0 }
    return after - before - overhead
}

private func procReadOverhead() throws -> UInt64 {
    let first = try procReadBytes()
    let second = try procReadBytes()
    return second >= first ? second - first : 0
}

private func procReadBytes() throws -> UInt64 {
    let text = try String(contentsOfFile: "/proc/self/io", encoding: .utf8)
    // `read_bytes` stays 0 on this filesystem; `rchar` counts bytes returned by read().
    for line in text.split(separator: "\n") where line.hasPrefix("rchar:") {
        let parts = line.split(separator: " ")
        if parts.count == 2, let value = UInt64(parts[1]) { return value }
    }
    throw CaseFailure(description: "rchar missing from /proc/self/io")
}

private func residentBytes() -> Int {
    guard let text = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) else { return 0 }
    for line in text.split(separator: "\n") where line.hasPrefix("VmRSS:") {
        let parts = line.split(separator: " ")
        if parts.count >= 2, let kb = Int(parts[1]) { return kb * 1024 }
    }
    return 0
}

private func expectWithinBudget(_ delta: UInt64, of file: OversizeFile, via operation: String) throws {
    let limit = UInt64(DrawingBudget.maximumBytes + readSlack)
    try expect(delta <= limit,
               "\(operation) read \(delta) bytes of a \(file.bytes)-byte drawing whose size metadata is \(liedSize) bytes; limit is \(limit)")
}

private func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw CaseFailure(description: message) }
}

private func expectThrows(_ message: String, _ body: () throws -> Void) throws {
    do {
        try body()
    } catch is CaseFailure {
        throw CaseFailure(description: message)
    } catch {
        return
    }
    throw CaseFailure(description: "\(message) did not throw")
}

private let smallScene = """
{"type":"excalidraw","version":2,"source":"MacDraw","elements":[],"appState":{"gridSize":20,"viewBackgroundColor":"#ffffff"},"files":{}}
"""

private func oversizeJSON() -> Data {
    let prefix = "{\"type\":\"excalidraw\",\"version\":2,\"elements\":[],\"appState\":{},\"files\":{},\"pad\":\""
    let suffix = "\"}"
    let total = DrawingBudget.maximumBytes + 262_144
    var data = Data(prefix.utf8)
    let fill = total - data.count - suffix.utf8.count
    data.append(Data(repeating: 0x41, count: fill))
    data.append(Data(suffix.utf8))
    return data
}

private func writeDrawing(named name: String, bytes: Data) throws -> URL {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("macdraw-unbounded-read", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appendingPathComponent(name)
    try bytes.write(to: url)
    return url
}
