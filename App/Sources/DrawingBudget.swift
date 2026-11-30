/// Largest .excalidraw file MacDraw will open. Drawings embed their images as base64, so this
/// leaves room for many pictures while refusing files that would only exhaust memory.
/// The Quick Look extensions have their own, smaller budget (QuickLook/Shared/DrawingBudget.swift).
enum DrawingBudget {
    static let maximumBytes = 64 * 1024 * 1024
}
