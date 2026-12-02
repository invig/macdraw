import Foundation
import FoundationNetworking
import UniformTypeIdentifiers

@_exported import Foundation
@_exported import FoundationNetworking

public struct Selector: Equatable, Hashable {
    public let name: String
    public init(_ name: String) { self.name = name }
}

extension NotificationCenter {
    public func addObserver(_ observer: Any, selector: Selector, name: Notification.Name?, object: Any?) {}
}

public enum NSApplication {
    public struct ModalResponse: Equatable {
        public let raw: Int
        public init(_ raw: Int) { self.raw = raw }
        public static let OK = ModalResponse(1)
        public static let cancel = ModalResponse(0)
        public static let alertFirstButtonReturn = ModalResponse(1000)
        public static let alertSecondButtonReturn = ModalResponse(1001)
    }
    public static func shared() {}
}

/// Records what the open panel was configured to do at the moment it was shown,
/// and which URLs it would hand back. The production handler builds the panel
/// itself, so the test arranges the person's selection here before the call.
public enum OpenPanelProbe {
    public static var userSelection: [URL] = []
    public static var presentations: [Presentation] = []
    public struct Presentation {
        public let canChooseDirectories: Bool
        public let canChooseFiles: Bool
        public let allowsMultipleSelection: Bool
        public let allowedContentTypes: [UTType]
    }
    public static func reset() {
        userSelection = []
        presentations = []
    }
}

open class NSView: NSObject {
    public init(frame: NSRect) { super.init() }
    open var window: NSWindow? { nil }
}

open class NSWindow: NSObject {
    open func makeFirstResponder(_ responder: NSView?) -> Bool { false }
}

open class NSViewController: NSObject {
    private var storedView: NSView?
    private var didLoad = false
    public override init() { super.init() }
    public init(nibName: String?, bundle: Bundle?) { super.init() }
    open func loadView() {}
    open func viewDidLoad() {}
    open func viewDidAppear() {}
    open func presentError(_ error: Error) {}
    open var view: NSView {
        get {
            if !didLoad {
                didLoad = true
                loadView()
                viewDidLoad()
            }
            return storedView ?? NSView(frame: .zero)
        }
        set { storedView = newValue }
    }
}

open class NSSavePanel: NSObject {
    public var nameFieldStringValue: String = ""
    public var directoryURL: URL?
    public var canCreateDirectories: Bool = false
    public var url: URL?
    public var allowedContentTypes: [UTType] = []
    open func beginSheetModal(for window: NSWindow, completionHandler: @escaping (NSApplication.ModalResponse) -> Void) {
        completionHandler(.cancel)
    }
    open func runModal() -> NSApplication.ModalResponse { .cancel }
}

open class NSOpenPanel: NSSavePanel {
    public var allowsMultipleSelection: Bool = false
    public var canChooseDirectories: Bool = false
    public var canChooseFiles: Bool = true

    /// URLs the panel would return, applying the settings in effect when it was shown.
    public var urls: [URL] {
        let picked = OpenPanelProbe.userSelection
        let kept = picked.filter { url in
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                return canChooseDirectories
            }
            guard canChooseFiles else { return false }
            if allowedContentTypes.isEmpty { return true }
            let ext = url.pathExtension.lowercased()
            let fileType = UTType.forFileExtension(ext)
            return allowedContentTypes.contains { allowed in
                allowed.identifier == "public.image" && UTType.imageExtensions.contains(ext)
                    || fileType.identifier == allowed.identifier
                    || fileType.conforms(to: allowed)
                    || allowed.conforms(to: fileType) && allowed.identifier == "public.image" && UTType.imageExtensions.contains(ext)
            }
        }
        if !allowsMultipleSelection, let first = kept.first { return [first] }
        return kept
    }

    private func record() {
        OpenPanelProbe.presentations.append(.init(
            canChooseDirectories: canChooseDirectories,
            canChooseFiles: canChooseFiles,
            allowsMultipleSelection: allowsMultipleSelection,
            allowedContentTypes: allowedContentTypes
        ))
    }

    public override func beginSheetModal(for window: NSWindow, completionHandler: @escaping (NSApplication.ModalResponse) -> Void) {
        record()
        completionHandler(.OK)
    }

    public override func runModal() -> NSApplication.ModalResponse {
        record()
        return .OK
    }
}

open class NSAlert: NSObject {
    public var messageText: String = ""
    public var informativeText: String = ""
    public init(error: Error) { super.init() }
    public override init() { super.init() }
    public func addButton(withTitle title: String) {}
    public func beginSheetModal(for window: NSWindow, completionHandler: ((NSApplication.ModalResponse) -> Void)? = nil) {
        completionHandler?(.cancel)
    }
    public func beginSheetModal(for window: NSWindow) {}
    public func runModal() -> NSApplication.ModalResponse { .cancel }
}

public enum NSSound {
    public static func beep() {}
}

public class NSWorkspace: NSObject {
    public static let shared = NSWorkspace()
    public func open(_ url: URL) -> Bool { true }
    public func activateFileViewerSelecting(_ urls: [URL]) {}
}

open class NSMenuItem: NSObject {
    public var action: Selector?
    public var tag: Int = 0
}

public protocol NSMenuItemValidation: NSObjectProtocol {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool
}
