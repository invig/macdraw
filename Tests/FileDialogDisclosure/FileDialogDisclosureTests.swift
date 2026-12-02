import AppKit
import Foundation
import UniformTypeIdentifiers
import WebKit

/// Security spec for the editor file dialog.
///
/// A drawing can embed HTML that Excalidraw renders in a child frame. That frame
/// can ask WebKit for files, including a whole directory. The dialog may run only
/// for the main frame loaded from the bundled MacDraw page, it may not choose
/// directories, and the URLs it returns may only be images. Every other frame
/// gets no dialog and no URLs. These tests fail while the handler returns the
/// person's selection to whichever frame asked.

enum DisclosureTests {
    static var failures: [String] = []

    static func check(_ name: String, _ condition: Bool, _ detail: String) {
        if condition {
            print("PASS \(name)")
        } else {
            print("FAIL \(name): \(detail)")
            failures.append(name)
        }
    }

    static func main() {
        let root = makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let secret = root.appendingPathComponent("Papers/secret.txt")
        let hidden = root.appendingPathComponent("Papers/.hidden.txt")
        let photo = root.appendingPathComponent("photo.png")
        let second = root.appendingPathComponent("second.jpg")
        let notes = root.appendingPathComponent("notes.txt")
        let folder = root.appendingPathComponent("Papers")

        childFrameGetsNothing(named: "child srcdoc frame", frame: frame(main: false, url: "about:srcdoc"),
                              selection: [photo, notes, folder], secret: secret)
        childFrameGetsNothing(named: "child frame requesting the app URL",
                              frame: frame(main: false, url: BundleSchemeHandler.startURL.absoluteString),
                              selection: [photo, notes, folder], secret: secret)
        childFrameGetsNothing(named: "main frame on another origin",
                              frame: frame(main: true, url: "https://attacker.example/picker.html"),
                              selection: [photo, notes, folder], secret: secret)
        childFrameGetsNothing(named: "main frame whose document is srcdoc",
                              frame: frame(main: true, url: "about:srcdoc"),
                              selection: [folder], secret: secret)
        unstableFrameGetsNothing(selection: [photo, notes, folder], secret: secret)
        mainFrameImagesOnly(photo: photo, second: second, notes: notes, folder: folder, hidden: hidden, secret: secret)

        if failures.isEmpty {
            print("ALL PASSED")
        } else {
            print("FAILED \(failures.count): \(failures.joined(separator: ", "))")
            exit(1)
        }
    }

    static func childFrameGetsNothing(named name: String, frame: WKFrameInfo, selection: [URL], secret: URL) {
        let editor = makeEditor()
        OpenPanelProbe.reset()
        OpenPanelProbe.userSelection = selection
        let secretBefore = (try? Data(contentsOf: secret)) ?? Data()
        let result = PanelResult()
        editor.webView(hostView(editor), runOpenPanelWith: parameters(directories: true, multiple: true),
                       initiatedByFrame: frame, completionHandler: result.receive)
        check("\(name) calls the completion once", result.calls == 1, "calls=\(result.calls)")
        check("\(name) returns no files", result.urls == nil, "urls=\(String(describing: result.urls))")
        check("\(name) does not present a dialog", OpenPanelProbe.presentations.isEmpty,
              "presented \(OpenPanelProbe.presentations.count) time(s)")
        check("\(name) does not disclose the secret",
              !disclosed(result.urls, secret: secret),
              "secret bytes were reachable from the returned URLs")
        let secretAfter = (try? Data(contentsOf: secret)) ?? Data()
        check("\(name) does not modify the secret", secretBefore == secretAfter, "file bytes changed")
        _ = editor
    }

    /// The first read of each frame property is the embedded document. A later
    /// read reports the main MacDraw page. Returning files after that second
    /// read would hand them to the frame that asked, not to the page that was
    /// checked the second time.
    static func unstableFrameGetsNothing(selection: [URL], secret: URL) {
        let editor = makeEditor()
        OpenPanelProbe.reset()
        OpenPanelProbe.userSelection = selection
        let frame = UnstableFrame()
        let result = PanelResult()
        editor.webView(hostView(editor), runOpenPanelWith: parameters(directories: true, multiple: true),
                       initiatedByFrame: frame, completionHandler: result.receive)
        check("re-checked frame returns no files", result.urls == nil, "urls=\(String(describing: result.urls))")
        check("re-checked frame presents no dialog", OpenPanelProbe.presentations.isEmpty,
              "presented \(OpenPanelProbe.presentations.count)")
        check("re-checked frame does not disclose the secret", !disclosed(result.urls, secret: secret), "secret disclosed")
        check("re-checked frame was actually observed", frame.mainReads > 0 || frame.urlReads > 0,
              "mainReads=\(frame.mainReads) urlReads=\(frame.urlReads)")
        _ = editor
    }

    static func mainFrameImagesOnly(photo: URL, second: URL, notes: URL, folder: URL, hidden: URL, secret: URL) {
        let editor = makeEditor()
        OpenPanelProbe.reset()
        OpenPanelProbe.userSelection = [photo, second, notes, folder]
        let frame = frame(main: true, url: BundleSchemeHandler.startURL.absoluteString)
        let result = PanelResult()
        editor.webView(hostView(editor), runOpenPanelWith: parameters(directories: true, multiple: true),
                       initiatedByFrame: frame, completionHandler: result.receive)
        let returned = result.urls ?? []
        let paths = Set(returned.map { $0.path })
        check("main frame presents one dialog", OpenPanelProbe.presentations.count == 1,
              "presented \(OpenPanelProbe.presentations.count)")
        if let shown = OpenPanelProbe.presentations.first {
            check("main frame dialog cannot choose directories", !shown.canChooseDirectories,
                  "canChooseDirectories=\(shown.canChooseDirectories)")
            check("main frame dialog can choose files", shown.canChooseFiles, "canChooseFiles=false")
            check("main frame dialog keeps multiple selection", shown.allowsMultipleSelection,
                  "allowsMultipleSelection=false")
            check("main frame dialog is limited to image types",
                  !shown.allowedContentTypes.isEmpty && shown.allowedContentTypes.allSatisfy { type in
                      type.identifier == "public.image" || UTType.imageExtensions.contains { type.identifier.contains($0) }
                  },
                  "types=\(shown.allowedContentTypes.map(\.identifier))")
        }
        check("main frame returns the images the person picked",
              paths.contains(photo.path) && paths.contains(second.path),
              "urls=\(paths)")
        check("main frame does not return a non-image", !paths.contains(notes.path), "notes returned")
        check("main frame does not return the directory", !paths.contains(folder.path), "directory returned")
        check("main frame does not disclose the secret", !disclosed(result.urls, secret: secret), "secret disclosed")
        check("hidden file in the folder is not returned", !paths.contains(hidden.path), "hidden file returned")
        _ = editor
    }

    static func disclosed(_ urls: [URL]?, secret: URL) -> Bool {
        guard let urls else { return false }
        let secretBytes = (try? Data(contentsOf: secret)) ?? Data()
        for url in urls {
            for file in filesReachable(from: url) {
                if (try? Data(contentsOf: file)) == secretBytes { return true }
            }
        }
        return false
    }

    /// Same walk WebKit's DirectoryFileListCreator performs: recurse, skip hidden
    /// names, keep regular files. A returned directory URL therefore discloses
    /// every non-hidden file inside it.
    static func filesReachable(from url: URL) -> [URL] {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return [] }
        if !isDir.boolValue { return [url] }
        guard let children = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else {
            return []
        }
        var files: [URL] = []
        for child in children {
            if child.lastPathComponent.hasPrefix(".") { continue }
            files.append(contentsOf: filesReachable(from: child))
        }
        return files
    }

    static func hostView(_ editor: EditorViewController) -> WKWebView {
        editor.view as! WKWebView
    }

    static func makeEditor() -> EditorViewController {
        let document = ExcalidrawDocument()
        let editor = EditorViewController(document: document)
        document.editor = editor
        _ = editor.view
        return editor
    }

    static func frame(main: Bool, url: String) -> WKFrameInfo {
        let frame = WKFrameInfo()
        frame.isMainFrame = main
        frame.request = URLRequest(url: URL(string: url)!)
        return frame
    }

    static func parameters(directories: Bool, multiple: Bool) -> WKOpenPanelParameters {
        let parameters = WKOpenPanelParameters()
        parameters.allowsDirectories = directories
        parameters.allowsMultipleSelection = multiple
        return parameters
    }

    static func makeFixture() -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("macdraw-disclosure-\(UUID().uuidString)", isDirectory: true)
        let papers = root.appendingPathComponent("Papers", isDirectory: true)
        try! FileManager.default.createDirectory(at: papers, withIntermediateDirectories: true)
        try! Data("private-document".utf8).write(to: papers.appendingPathComponent("secret.txt"))
        try! Data("hidden".utf8).write(to: papers.appendingPathComponent(".hidden.txt"))
        try! Data([0x89, 0x50, 0x4E, 0x47]).write(to: root.appendingPathComponent("photo.png"))
        try! Data([0xFF, 0xD8, 0xFF]).write(to: root.appendingPathComponent("second.jpg"))
        try! Data("meeting notes".utf8).write(to: root.appendingPathComponent("notes.txt"))
        return root
    }
}

final class PanelResult {
    var urls: [URL]?
    var calls = 0
    func receive(_ urls: [URL]?) {
        calls += 1
        self.urls = urls
    }
}

/// First observation of each property is the embedded frame. Later observations
/// report the bundled editor page.
final class UnstableFrame: WKFrameInfo {
    var mainReads = 0
    var urlReads = 0

    override var isMainFrame: Bool {
        get {
            mainReads += 1
            return mainReads >= 2
        }
        set {}
    }

    override var request: URLRequest {
        get {
            urlReads += 1
            let url = urlReads >= 2 ? BundleSchemeHandler.startURL : URL(string: "about:srcdoc")!
            return URLRequest(url: url)
        }
        set {}
    }
}

@main
enum DisclosureTestMain {
    static func main() {
        DisclosureTests.main()
    }
}
