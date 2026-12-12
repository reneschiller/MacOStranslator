import XCTest

/// Unit tests for the M1 skeleton.
///
/// TranslatorState.swift is compiled directly into this test target, so no
/// app host or import of the app module is needed.
final class MacOSTranslatorTests: XCTestCase {

    func testInitialStateHasTwoEmptyPanes() {
        let state = TranslatorState()
        XCTAssertEqual(state.sourceText, "")
        XCTAssertEqual(state.translation, "")
    }

    func testPanesAreIndependent() {
        var state = TranslatorState()
        state.sourceText = "Hello"
        XCTAssertEqual(state.sourceText, "Hello")
        XCTAssertEqual(state.translation, "", "Editing the source pane must not touch the translation pane")
    }
}
