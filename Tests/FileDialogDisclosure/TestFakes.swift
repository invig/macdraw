import AppKit
import Foundation

/// Stand-ins for types the editor file mentions but the open-panel path does not call.
/// The real `EditorViewController` and `BundleSchemeHandler` are compiled in.
final class ExcalidrawDocument: NSObject {
    var sceneJSON: String?
    var fileURL: URL?
    var displayName: String? = "Drawing"
    weak var editor: EditorViewController?
    func editorDidChange() {}
    func editorDidSerialize(_ json: String) {}
}

enum LibraryStore {
    static func load() -> String? { nil }
    static func save(_ json: String) -> Bool { false }
}

struct ExportOptions {
    enum Format { case png, svg }
    var format: Format = .png
    var scriptValue: [String: Any] { [:] }
}

final class ExportPanel: NSObject {
    let panel = NSSavePanel()
    init(format: ExportOptions.Format?, hasSelection: Bool, baseName: String, directory: URL?) {}
    func commit() -> ExportOptions { ExportOptions() }
}
