import Foundation

/// A user-facing error state (M6). The translator window shows `message` in the
/// target pane; the unit tests verify the mapping from low-level errors to these
/// states (unsupported language, missing model, missing permission).
enum UserFacingError: Equatable, Sendable {
    /// The chosen language (pair) is not supported by on-device translation.
    case unsupportedLanguage
    /// The on-device language model for the pair is not downloaded yet.
    case missingModel
    /// The Accessibility permission for the global shortcut is missing.
    case missingPermission
    /// Anything else, with a readable message.
    case generic(String)
}

extension UserFacingError {
    /// Plain-language message shown in the translator window.
    var message: String {
        switch self {
        case .unsupportedLanguage:
            return "This language is not supported by on-device translation on this device."
        case .missingModel:
            return "The on-device language model for this language pair is not downloaded yet. " +
                   "The first translation in a new pair may offer to download it (about 50–100 MB)."
        case .missingPermission:
            return "The global shortcut needs Accessibility access. Grant it in " +
                   "System Settings › Privacy & Security › Accessibility — manual translation works without it."
        case .generic(let text):
            return text
        }
    }
}

/// Maps low-level errors to user-facing error states (M6). Pure Foundation so the
/// unit tests exercise it directly.
enum ErrorStateMapper: Sendable {
    /// The missing-permission state is not an Error (the keyboard tap simply
    /// never fires), so it is produced directly rather than mapped from one.
    static func missingPermission() -> UserFacingError { .missingPermission }

    /// Maps any error thrown by the translation pipeline to a user-facing state.
    static func map(_ error: Error) -> UserFacingError {
        if let translationError = error as? TranslationError {
            switch translationError {
            case .unsupportedLanguagePair:
                return .unsupportedLanguage
            case .modelUnavailable:
                return .missingModel
            case .emptyText, .systemTooOld, .translationFailed:
                return .generic(translationError.errorDescription ?? "Translation failed. Please try again.")
            }
        }
        return .generic(error.localizedDescription)
    }
}
