import Foundation

/// Records sheets and page calls the real library-install code makes.
public enum ShimLog {
    private static let lock = NSLock()
    private static var scripts: [(body: String, arguments: [String: Any])] = []
    private static var sheetNotes: [String] = []
    private static var modalNotes: [String] = []

    public static func reset() {
        lock.lock()
        scripts = []
        sheetNotes = []
        modalNotes = []
        lock.unlock()
    }

    public static func recordScript(_ body: String, _ arguments: [String: Any]) {
        lock.lock()
        scripts.append((body, arguments))
        lock.unlock()
    }

    public static func recordSheet(_ text: String) {
        lock.lock()
        sheetNotes.append(text)
        lock.unlock()
    }

    public static func recordModal(_ text: String) {
        lock.lock()
        modalNotes.append(text)
        lock.unlock()
    }

    /// JSON strings passed to window.macdraw.importLibrary.
    public static func importedLibraryJSON() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return scripts.compactMap { call in
            guard call.body.contains("importLibrary") else { return nil }
            return call.arguments["json"] as? String
        }
    }

    /// Informative text of the Add/Cancel confirmation sheet.
    public static func confirmationTexts() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return sheetNotes
    }

    /// Informative text of alerts shown with runModal (rejections and failures).
    public static func modalTexts() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return modalNotes
    }
}
