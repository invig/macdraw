import AppKit

/// Stand-in for EditorViewController, which cannot be built here: its @objc hooks need
/// the Objective-C runtime. LibraryImporter still calls this type's importLibrary.
///
/// The real method (EditorViewController.swift:69-89) shows a sheet whose text is
/// "From “\(name)” on libraries.excalidraw.com." and, when Add is clicked, passes the
/// same json string to window.macdraw.importLibrary. Nothing in that method reads the
/// URL again. This double records that handoff so a test can see which bytes were accepted.
final class EditorViewController: NSViewController {
    private weak var document: ExcalidrawDocument?
    private(set) var isReady = true

    init(document: ExcalidrawDocument) {
        self.document = document
        super.init(nibName: nil, bundle: nil)
    }

    func reloadFromDocument() {}

    func serialize(_ completion: @escaping (String?) -> Void) { completion(document?.sceneJSON) }

    func importLibrary(_ json: String, name: String) {
        ShimLog.recordSheet("From “\(name)” on libraries.excalidraw.com.")
        ShimLog.recordScript("await window.macdraw.importLibrary(json)", ["json": json])
    }
}
