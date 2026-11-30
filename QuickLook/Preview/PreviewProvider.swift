import AppKit
import QuickLookUI
import UniformTypeIdentifiers

/// Space-bar Quick Look previews for .excalidraw files.
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let json: String
        do {
            json = try SceneRenderer.readScene(at: request.fileURL)
        } catch CocoaError.fileReadTooLarge {
            return Self.message("Drawing is too large to preview")
        }
        guard let png = try await SceneRenderer.shared.renderPNG(sceneJSON: json, maxPixels: 2400),
              let rep = NSBitmapImageRep(data: png) else {
            return Self.message("Empty drawing")
        }
        // Rendered at 2x; show at half size in points so it's crisp on Retina.
        let size = CGSize(width: CGFloat(rep.pixelsWide) / 2, height: CGFloat(rep.pixelsHigh) / 2)
        return QLPreviewReply(dataOfContentType: .png, contentSize: size) { _ in png }
    }

    private static func message(_ text: String) -> QLPreviewReply {
        QLPreviewReply(dataOfContentType: .plainText, contentSize: CGSize(width: 400, height: 120)) { _ in
            Data(text.utf8)
        }
    }
}
