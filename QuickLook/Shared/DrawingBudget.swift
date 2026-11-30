/// Largest drawing the Quick Look extensions will read or hand to the renderer. Finder asks for
/// thumbnails of any .excalidraw file it shows, so anything bigger gets the generic icon instead
/// of being loaded into the extension (and copied again into the web view).
enum DrawingBudget {
    static let maximumBytes = 16 * 1024 * 1024
}
