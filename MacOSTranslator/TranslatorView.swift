import SwiftUI

/// The translator window: source and target language dropdowns on top, two
/// equal panes below — editable source text on the left, the translation on
/// the right. A "Translate" button translates immediately; the app also
/// translates automatically ~0.5 s after the user stops typing (M2).
struct TranslatorView: View {
    @StateObject private var viewModel = TranslatorViewModel(service: SystemTranslationService(), preferences: .shared)

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Picker("Source language", selection: $viewModel.sourceLanguage) {
                    Text("Detect language").tag(SupportedLanguage?.none)
                    ForEach(SupportedLanguage.all) { language in
                        Text(language.name).tag(SupportedLanguage?.some(language))
                    }
                }
                .frame(maxWidth: .infinity)

                Picker("Target language", selection: $viewModel.targetLanguage) {
                    ForEach(SupportedLanguage.all) { language in
                        Text(language.name).tag(language)
                    }
                }
                .frame(maxWidth: .infinity)
            }

            HSplitView {
                VStack(alignment: .leading, spacing: 4) {
                    TextEditor(text: $viewModel.sourceText)
                        .font(.body)
                    HStack {
                        Text(viewModel.detectedLanguage.map { "Detected: \($0.name)" } ?? "")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if viewModel.isTranslating {
                            ProgressView()
                                .scaleEffect(0.7)
                        }
                        Button("Translate") {
                            Task { await viewModel.translateNow() }
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                }
                .frame(minWidth: 0)

                VStack(alignment: .leading, spacing: 4) {
                    ScrollView {
                        let output = viewModel.translation.isEmpty ? (viewModel.errorMessage ?? "") : viewModel.translation
                        Text(output)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .textSelection(.enabled)
                    }
                }
                .frame(minWidth: 0)
            }
        }
        .padding(8)
    }
}

#Preview {
    TranslatorView()
        .frame(width: 700, height: 360)
}
