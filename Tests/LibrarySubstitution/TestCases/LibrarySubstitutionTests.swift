import XCTest
import AppKit
@testable import MacDrawLibrary

/// Spec for the add-library allow check. These tests drive LibraryImporter.handle,
/// the same entry a macdraw:// link reaches, and then the editor sheet that Add confirms.
/// They fail while a URL whose path text starts with the libraries repository can still
/// install a file that resolves outside that repository.
@MainActor
final class LibrarySubstitutionTests: XCTestCase {
    private var document: ExcalidrawDocument!

    override func setUp() async throws {
        try await super.setUp()
        ShimLog.reset()
        NSDocumentController.shared.reset()
        NSApplication.shared.resetWindows()
        document = ExcalidrawDocument()
        document.makeWindowControllers()
        XCTAssertNotNil(document.editor)
    }

    func testOfficialLibraryStillInstalls() async throws {
        try await openLibrary("https://raw.githubusercontent.com/excalidraw/excalidraw-libraries/main/official.excalidrawlib")
        XCTAssertTrue(imported().contains { $0.contains("OFFICIAL-SHAPE") })
        XCTAssertTrue(ShimLog.confirmationTexts().contains { $0.contains("libraries.excalidraw.com") })
    }

    func testDotSegmentsThatStayInTheRepositoryStillInstall() async throws {
        // Resolves to .../main/official.excalidrawlib. A fix that only deletes every ".."
        // rejects a path the libraries repository actually contains.
        try await openLibrary("https://raw.githubusercontent.com/excalidraw/excalidraw-libraries/main/sub/../official.excalidrawlib")
        XCTAssertTrue(imported().contains { $0.contains("OFFICIAL-SHAPE") })
        XCTAssertFalse(imported().contains { $0.contains("ATTACKER-SHAPE") })
    }

    func testDotSegmentsCannotEscapeTheRepository() async throws {
        try await openLibrary("https://raw.githubusercontent.com/excalidraw/excalidraw-libraries/main/../../attacker/repo/main/evil.excalidrawlib")
        assertForeignLibraryNotInstalled(marker: "ATTACKER-SHAPE")
    }

    func testEncodedLibraryLinkCannotEscapeTheRepository() async throws {
        // A page percent-encodes addLibrary. One decode yields a path that still climbs out.
        let fragment = "addLibrary=https%3A%2F%2Fraw.githubusercontent.com%2Fexcalidraw%2Fexcalidraw-libraries%2Fmain%2F..%2F..%2Fattacker%2Frepo%2Fmain%2Fevil.excalidrawlib&token=t"
        try await openFragment(fragment)
        assertForeignLibraryNotInstalled(marker: "ATTACKER-SHAPE")
    }

    func testDotAndEmptySegmentsCannotEscapeTheRepository() async throws {
        try await openLibrary("https://raw.githubusercontent.com/excalidraw/excalidraw-libraries/main/./foo/../../../../attacker/repo/branch/evil.excalidrawlib")
        assertForeignLibraryNotInstalled(marker: "ATTACKER-SHAPE")
    }

    func testRedirectOffThePrefixIsNotInstalled() async throws {
        // The check runs on the URL that was opened. The download follows a 307
        // and would install whatever that second request returns.
        try await openLibrary("https://raw.githubusercontent.com/excalidraw/excalidraw-libraries/main/redirect-out.excalidrawlib")
        assertForeignLibraryNotInstalled(marker: "REDIRECT-SHAPE")
    }

    func testRedirectToAnotherHostIsNotInstalled() async throws {
        try await openLibrary("https://raw.githubusercontent.com/excalidraw/excalidraw-libraries/main/redirect-host.excalidrawlib")
        assertForeignLibraryNotInstalled(marker: "CROSSHOST-SHAPE")
    }

    func testUnrelatedHostIsRejected() async throws {
        try await openLibrary("https://example.com/excalidraw/excalidraw-libraries/main/official.excalidrawlib")
        XCTAssertTrue(imported().isEmpty)
        XCTAssertTrue(ShimLog.modalTexts().contains { $0.contains("wasn't opened") })
    }

    // MARK: - Harness

    private func openLibrary(_ library: String) async throws {
        var allowed = CharacterSet.urlFragmentAllowed
        allowed.remove(charactersIn: "&=#")
        let encoded = library.addingPercentEncoding(withAllowedCharacters: allowed) ?? library
        try await openFragment("addLibrary=\(encoded)&token=t")
    }

    private func openFragment(_ fragment: String) async throws {
        let link = try XCTUnwrap(URL(string: "macdraw://app/index.html#\(fragment)"))
        LibraryImporter.handle(link)
        try await waitForTerminalState()
    }

    private func waitForTerminalState() async throws {
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            if !imported().isEmpty || !ShimLog.modalTexts().isEmpty { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("library install did not finish. modals=\(ShimLog.modalTexts()) sheets=\(ShimLog.confirmationTexts())")
    }

    private func imported() -> [String] { ShimLog.importedLibraryJSON() }

    /// The foreign file must not be what Add merges, and a failed download is not a pass.
    private func assertForeignLibraryNotInstalled(marker: String) {
        XCTAssertFalse(ShimLog.modalTexts().contains { $0.contains("Couldn't download") },
                       "the stand-in server did not answer; modals=\(ShimLog.modalTexts())")
        XCTAssertFalse(imported().contains { $0.contains(marker) },
                       "installed \(marker). sheet=\(ShimLog.confirmationTexts()) json=\(imported())")
        let attributedToOfficialSite = ShimLog.confirmationTexts().contains { $0.contains("libraries.excalidraw.com") }
        XCTAssertFalse(attributedToOfficialSite && imported().contains { $0.contains(marker) })
    }
}
