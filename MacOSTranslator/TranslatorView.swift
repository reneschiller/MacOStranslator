import SwiftUI

/// The translator window: two equal panes side by side — source text on the
/// left, translation on the right. For milestone M1 both panes are empty
/// placeholders; real text and translation arrive in M2.
struct TranslatorView: View {
    @State private var state = TranslatorState()

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 4) {
                Text("Source")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $state.sourceText)
            }
            .frame(minWidth: 0)

            VStack(alignment: .leading, spacing: 4) {
                Text("Translation")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(state.translation)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(minWidth: 0)
        }
        .padding(8)
    }
}

#Preview {
    TranslatorView()
        .frame(width: 700, height: 360)
}
