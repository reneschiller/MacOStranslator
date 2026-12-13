import SwiftUI

/// The history sheet (M7, SPEC.md section 2 item 9): the last 20 translations,
/// newest first, kept in the app only (SwiftData on disk, no cloud). Clicking
/// an entry puts its text back into the translator; "Clear" empties the history.
struct HistoryView: View {
    @ObservedObject var viewModel: TranslatorViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("History")
                    .font(.headline)
                Spacer()
                Button("Clear") {
                    viewModel.clearHistory()
                }
                .disabled(viewModel.historyEntries.isEmpty)
                .help("Delete all saved translations")
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(8)

            Divider()

            if viewModel.historyEntries.isEmpty {
                Text("No translations yet. Every translation you make is listed here (up to 20).")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
                Spacer()
            } else {
                List(viewModel.historyEntries) { entry in
                    Button {
                        Task {
                            await viewModel.restoreFromHistory(entry)
                            dismiss()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(snippet(entry.sourceText))
                                    .lineLimit(1)
                                Spacer()
                                Text(languageLabel(entry))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(snippet(entry.translation))
                                .lineLimit(1)
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help("Translate this again")
                }
                .listStyle(.plain)
            }
        }
        .frame(minWidth: 440, minHeight: 280)
    }

    /// One-line preview of a text (newlines become spaces), capped in length.
    private func snippet(_ text: String) -> String {
        let oneLine = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return oneLine.count > 80 ? String(oneLine.prefix(80)) + "…" : oneLine
    }

    /// "English → German" style label for a history entry.
    private func languageLabel(_ entry: HistoryEntry) -> String {
        let source = entry.sourceLanguageCode.flatMap { SupportedLanguage.with(code: $0) }?.name ?? "Auto"
        let target = SupportedLanguage.with(code: entry.targetLanguageCode)?.name ?? entry.targetLanguageCode
        return "\(source) → \(target)"
    }
}
