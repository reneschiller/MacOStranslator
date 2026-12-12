import Foundation

/// Holds the text shown in the two panes of the translator window.
///
/// M1 keeps this deliberately empty: both panes start blank and translation
/// is not wired up yet (that is milestone M2). The type is compiled into the
/// app target and the test target so the unit tests can exercise it without
/// launching the app.
struct TranslatorState: Equatable {
    /// Text in the left (source) pane.
    var sourceText: String = ""
    /// Text in the right (translation) pane.
    var translation: String = ""
}
