import SwiftUI
import AppKit

/// The translator window. Owner feedback (issue #5 iteration): each pane is a
/// column with its own header row, so all headers, text boxes, and footers sit
/// at the same height. The panes are separated by equal fixed-width gaps (no
/// divider lines); the swap arrows sit centered above the first gap, between
/// the source and the offline target pane. Each Apple text box carries a small
/// in-box title at its top-left inside the box, in the same formatting and
/// position as the AI pane's section labels ("Casual"/"Professional"): the
/// source box is titled "Source text", the offline box "offline translation"
/// with its Copy button at the top-right inside the box; the offline box also
/// keeps its "Mac OS Offline Translation" caption in the line underneath the
/// box. The header controls use
/// fixed widths, so opening the AI pane (the window grows from ~700 to ~1050 pt)
/// never resizes the buttons — only the text boxes adjust. Issue #8
/// (sub-issue of #5): when an AI provider is configured (API key in the
/// Keychain) and the user's toggle is on, a third equal pane on the right shows
/// the AI translation; an "AI" button at the right edge of the target column's
/// header shows/hides it. The AI pane shows its provider + model line
/// underneath the box, next to the privacy line.
struct TranslatorView: View {
    @StateObject private var viewModel = TranslatorViewModel(
        service: SystemTranslationService(),
        preferences: .shared,
        clipboard: SystemClipboardWriter(),
        isAccessibilityGranted: { AccessibilityTrust.isTrusted() },
        history: SharedHistoryStore.shared
    )
    // M7 owner acceptance: the pane font size follows this preference live.
    @ObservedObject private var preferences = Preferences.shared
    // Issue #8: the optional third (AI) pane and its configured state.
    @StateObject private var aiSettings = AIProviderSettings.shared
    @StateObject private var aiPane = AIPaneViewModel()

    /// Point size applied to both text panes.
    private var paneFontSize: Double { preferences.paneFontSize.pointSize }

    /// Issue #14: the dropdown content — the two preferred languages pinned at
    /// the top, then all remaining supported languages (the pickers draw a
    /// divider between the two groups). Follows the Preferences live.
    private var dropdownLanguages: (pinned: [SupportedLanguage], rest: [SupportedLanguage]) {
        SupportedLanguage.dropdownLanguages(firstPreferred: preferences.preferredTargetLanguage,
                                            secondPreferred: preferences.secondPreferredTargetLanguage)
    }

    /// Fixed height of every pane's header row, so the text boxes of all
    /// panes start at exactly the same height.
    private static let headerHeight: CGFloat = 26

    /// Fixed height of every pane's footer/bottom line, so the text boxes of
    /// all panes also end at exactly the same height.
    private static let footerHeight: CGFloat = 24

    /// Fixed gap between two panes — the same everywhere, so the text boxes
    /// have equal distances to each other. No divider lines are drawn.
    private static let gapWidth: CGFloat = 24

    /// Fixed width of the language dropdowns, wide enough that the full
    /// label + selected language stay visible; they never resize with the
    /// window.
    private static let pickerWidth: CGFloat = 250

    /// Fixed height of the in-box title row at the top of every text box, so
    /// the placeholder and content of all boxes (including the AI pane) start
    /// at exactly the same height.
    private static let inBoxTitleHeight: CGFloat = 24

    var body: some View {
        VStack(spacing: 8) {
            // M6: missing-permission error state — manual translation still works.
            if viewModel.showsPermissionHint {
                Text(ErrorStateMapper.missingPermission().message)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.orange, in: .rect(cornerRadius: 6))
            }

            // One column per pane; every column has the same structure (header
            // row, text box, footer), so nothing sits at a different height.
            HStack(spacing: 0) {
                // MARK: Source column — source language dropdown + Auto above
                // the source text box. Issue #13: the columns are extracted
                // into computed properties so the large body expression stays
                // type-checkable (pure refactor, no behavior change).
                sourceColumn

                // Owner feedback: equal fixed gap between the panes, no
                // divider line; the swap (language toggle) arrows sit
                // centered above the gap between source and offline target.
                swapGap

                // MARK: Offline target column — target language dropdown above
                // the offline translation box; the AI toggle sits at the right
                // edge of this header (extracted into `targetColumn`).
                targetColumn

                // Owner feedback: same equal fixed gap before the AI pane —
                // no divider line. Three equal panes when shown.
                if aiPane.showsPane {
                    Color.clear
                        .frame(width: Self.gapWidth)

                    aiColumn
                }
            }

            // M6: remembers the window position across launches.
            WindowGeometryObserver(store: WindowFrameStore())
                .frame(width: 0, height: 0)
        }
        .padding(8)
        // M7: history sheet with the last 20 translations.
        .sheet(isPresented: $viewModel.showsHistory, onDismiss: {
            // Issue #13: after the History sheet closes, focus returns to the
            // source box.
            refocusSource()
        }) {
            HistoryView(viewModel: viewModel)
        }
        // Issue #8: keep the AI pane in sync with the source text and the
        // languages, and re-check whether an API key is stored when the
        // window appears (the key may have been added or removed in
        // Preferences while this window was closed).
        .onAppear {
            aiSettings.refreshHasStoredAPIKey()
            pushInputsToAIPane()
            // Issue #13: when the window appears, the source box takes focus
            // so typing works immediately (the result-selection exception
            // still applies inside the registry).
            refocusSource()
        }
        .onChange(of: viewModel.sourceText) { _ in pushInputsToAIPane() }
        .onChange(of: viewModel.sourceLanguage) { _ in
            pushInputsToAIPane()
            // Issue #13: after a language dropdown change, focus returns to
            // the source box.
            refocusSource()
        }
        .onChange(of: viewModel.targetLanguage) { _ in
            pushInputsToAIPane()
            // Issue #13: after a language dropdown change, focus returns to
            // the source box.
            refocusSource()
        }
        .onChange(of: viewModel.detectedLanguage) { _ in pushInputsToAIPane() }
        .onChange(of: aiSettings.hasStoredAPIKey) { _ in pushInputsToAIPane() }
        // Issue #8: when the AI pane is shown or hidden, the window grows to
        // ~1050 pt (three panes) or returns to ~700 pt (two panes). The
        // position and height are kept; a saved frame is still restored by
        // the WindowGeometryObserver above.
        .onChange(of: aiPane.showsPane) { visible in
            DispatchQueue.main.async {
                guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "translator" }) else { return }
                var frame = window.frame
                frame.size.width = AIPaneLayout.width(paneVisible: visible)
                window.setFrame(frame, display: true)
            }
        }
    }

    /// Issue #13: the source column (header with the source language dropdown
    /// and Auto button, the source text box, the footer with Clear/History/
    /// Translate), extracted from the body so the large view expression stays
    /// type-checkable. Verbatim move — no behavior change.
    private var sourceColumn: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Picker("Source language", selection: $viewModel.sourceLanguage) {
                    Text("Detect language").tag(SupportedLanguage?.none)
                    // Issue #14: the two preferred languages pinned at the
                    // top, then a divider, then all remaining languages.
                    ForEach(dropdownLanguages.pinned) { language in
                        Text(language.name).tag(SupportedLanguage?.some(language))
                    }
                    Divider()
                    ForEach(dropdownLanguages.rest) { language in
                        Text(language.name).tag(SupportedLanguage?.some(language))
                    }
                }
                // Fixed width: header controls never resize with the
                // window; wide enough for the full language text.
                .frame(width: Self.pickerWidth)

                // M6 acceptance: small control to switch back to
                // auto-detect when a fixed source is active (e.g. after a
                // swap).
                Button("Auto") {
                    viewModel.enableAutoDetect()
                    // Issue #13: after using the window's controls, focus
                    // returns to the source box (unless the result text
                    // is selected — that selection keeps focus).
                    refocusSource()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .frame(width: 48)
                .opacity(viewModel.sourceLanguage == nil ? 0 : 1)
                .disabled(viewModel.sourceLanguage == nil)
                .help("Detect language automatically")
            }
            .frame(height: Self.headerHeight)

            // M6 acceptance: the source input looks like a proper text
            // editor — a clearly visible editable area, and the
            // placeholder is aligned exactly with the text caret.
            // Owner feedback: a small in-box title ("Source text") at
            // the top-left inside the box, same formatting and position
            // as the AI pane's section labels ("Casual"/"Professional").
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .textBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text("Source text")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(height: Self.inBoxTitleHeight)
                    .padding(.leading, 8)
                    .padding(.top, 8)
                    ZStack(alignment: .topLeading) {
                        TextPane(text: $viewModel.sourceText,
                                 isEditable: true,
                                 isError: false,
                                 selectAllSignal: .constant(0),
                                 fontSize: paneFontSize,
                                 isSpellCheckingEnabled: preferences.spellCheckingEnabled,
                                 isAutocorrectionEnabled: preferences.autocorrectionEnabled,
                                 spellCheckLanguage: SpellCheckLanguage.forSource(viewModel.sourceLanguage),
                                 isFocusTarget: true)
                        if viewModel.sourceText.isEmpty {
                            Text("Type or paste text to translate…")
                                .font(.system(size: paneFontSize))
                                .foregroundStyle(.tertiary)
                                // Exactly the text view's textContainerInset,
                                // so the placeholder sits on the caret.
                                .padding(.leading, 8)
                                .padding(.top, 8)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                // M6: footer shows the detected language and the character count.
                Text(viewModel.detectedLanguage.map { "Detected: \($0.name)" } ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if viewModel.characterCount > 0 {
                    Text("\(viewModel.characterCount) characters")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if viewModel.isTranslating {
                    ProgressView()
                        .scaleEffect(0.7)
                }
                // M7 owner request: Clear empties the source box (and
                // with it the translation); sits left of History, which
                // sits left of Translate (owner feedback).
                Button("Clear") {
                    viewModel.clearSource()
                    // Issue #13: focus returns to the source box.
                    refocusSource()
                }
                .disabled(viewModel.sourceText.isEmpty)
                .help("Clear the source text")
                Button {
                    viewModel.showsHistory = true
                } label: {
                    Label("History", systemImage: "clock.arrow.counterclockwise")
                }
                .help("Show recent translations")
                Button("Translate") {
                    Task { await viewModel.translateNow() }
                    // Issue #13: focus returns to the source box.
                    refocusSource()
                }
                .keyboardShortcut(.defaultAction)
            }
            .frame(height: Self.footerHeight)
        }
        .frame(maxWidth: .infinity)
    }

    /// Issue #13: the fixed gap between the source and offline target panes
    /// with the swap (⇄) button centered above it (extracted from the body).
    private var swapGap: some View {
        ZStack(alignment: .top) {
            Button {
                Task { await viewModel.swapLanguages() }
                // Issue #13: focus returns to the source box.
                refocusSource()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
            }
            .buttonStyle(.borderless)
            .help("Swap languages")
        }
        .frame(width: Self.gapWidth)
    }

    /// Issue #13: the offline target column (header with the target language
    /// dropdown and the AI toggle, the read-only result box with its Copy
    /// button, the "Mac OS Offline Translation" caption), extracted from the
    /// body. Verbatim move — no behavior change.
    private var targetColumn: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Picker("Target language", selection: $viewModel.targetLanguage) {
                    // Issue #14: the two preferred languages pinned at the
                    // top, then a divider, then all remaining languages.
                    ForEach(dropdownLanguages.pinned) { language in
                        Text(language.name).tag(language)
                    }
                    Divider()
                    ForEach(dropdownLanguages.rest) { language in
                        Text(language.name).tag(language)
                    }
                }
                // Fixed width: header controls never resize with the
                // window; wide enough for the full language text.
                .frame(width: Self.pickerWidth)
                // Issue #14: small switch button next to the target dropdown —
                // toggles the target between the two preferred languages. The
                // assignment re-translates the current source text immediately
                // (issue #11); a same-language target shows the issue-#10 info
                // state (the AI pane then optimizes when configured). The ⇄
                // swap button above the gap stays unchanged.
                Button {
                    viewModel.togglePreferredTargetLanguage()
                    // Issue #13: after using the window's controls, focus
                    // returns to the source box.
                    refocusSource()
                } label: {
                    Image(systemName: "repeat")
                }
                .buttonStyle(.borderless)
                .help("Switch the target language between the two preferred languages")
                Spacer()
                // Issue #8: show/hide toggle for the third (AI) pane, at
                // the right edge above the offline target box. Only
                // offered when an AI provider is configured (API key
                // stored); without a key there is no AI UI anywhere.
                if aiPane.isConfigured {
                    Button {
                        aiPane.togglePane()
                        // Issue #13: focus returns to the source box.
                        refocusSource()
                    } label: {
                        Label("AI", systemImage: "sparkles")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(aiPane.showsPane ? .accentColor : .gray)
                    .help("Show or hide the AI translation pane")
                }
            }
            .frame(height: Self.headerHeight)

            // M6: read-only, selectable result; after a shortcut-triggered
            // translation the result is selected automatically.
            // Owner feedback: the offline box looks like an AI section —
            // a small in-box title ("offline translation") at the
            // top-left inside the box (same formatting/position as
            // "Casual") and the Copy button at the top-right inside the
            // box, like the AI sections' copy buttons.
            let isError = viewModel.errorMessage != nil && viewModel.translation.isEmpty
            let output = viewModel.translation.isEmpty ? (viewModel.errorMessage ?? "") : viewModel.translation
            // Issue #10: when source and target language are the same, the
            // offline box shows a calm info state (grey, not red) — no
            // engine call happened, so there is nothing else to show.
            let infoText = viewModel.sameLanguageInfo ? TranslatorViewModel.sameLanguageInfoMessage : nil
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .textBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text("offline translation")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(viewModel.copyConfirmation ? "Copied" : "Copy") {
                            viewModel.copyTranslation()
                            // Issue #13: focus returns to the source box,
                            // unless the result text is selected — that
                            // selection keeps focus for Cmd+C/Cmd+V.
                            refocusSource()
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .disabled(viewModel.translation.isEmpty)
                        .help("Copy the translation to the clipboard")
                    }
                    .frame(height: Self.inBoxTitleHeight)
                    .padding(.leading, 8)
                    // Keep a little space between the Copy button and the
                    // right inner box frame, like the AI sections' copy
                    // buttons (8 pt padding there).
                    .padding(.trailing, 8)
                    .padding(.top, 8)
                    ZStack(alignment: .topLeading) {
                        // Issue #2: the translation (output) box stays without
                        // spell checking.
                        TextPane(text: .constant(output),
                                 isEditable: false,
                                 isError: isError,
                                 selectAllSignal: $viewModel.selectResultSignal,
                                 fontSize: paneFontSize,
                                 isSpellCheckingEnabled: false,
                                 isAutocorrectionEnabled: false,
                                 spellCheckLanguage: nil)
                        // Owner request: the empty offline box shows a dark grey
                        // description, aligned like the source box's placeholder.
                        // Issue #10: with the same language on both sides the
                        // box instead shows the "nothing to translate" info text
                        // (same calm grey styling, not an error).
                        if output.isEmpty {
                            Text(infoText ?? "Offline translation appears here")
                                .font(.system(size: paneFontSize))
                                .foregroundStyle(.secondary)
                                .padding(.leading, 8)
                                .padding(.top, 8)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Owner feedback: the offline box's description lives in a
            // line underneath the box — the same place where the AI pane
            // shows provider + model and the privacy line.
            HStack(spacing: 4) {
                Text("Mac OS Offline Translation")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(height: Self.footerHeight)
        }
        .frame(maxWidth: .infinity)
    }

    /// Issue #13: the third (AI) pane column — header row with the mode
    /// indicator and the AIPaneView (extracted from the body).
    private var aiColumn: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Header row keeps the AI box at the same height as the
            // other two boxes; it shows the current mode, e.g.
            // "EN → EN · optimize" when source and target language
            // are the same (issue #10).
            HStack(spacing: 4) {
                Text(aiPane.modeIndicator)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(height: Self.headerHeight)
            AIPaneView(pane: aiPane,
                       fontSize: paneFontSize,
                       isSourceEmpty: viewModel.sourceText.isEmpty)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity)
    }

    /// Issue #8: hands the current source text and languages to the AI pane.
    private func pushInputsToAIPane() {
        aiPane.update(sourceText: viewModel.sourceText,
                      sourceLanguage: viewModel.sourceLanguage ?? viewModel.detectedLanguage,
                      targetLanguage: viewModel.targetLanguage)
    }

    /// Issue #13: asks the SourceFocusRegistry to focus the source box (the
    /// registry itself skips the move while the result text is selected, so
    /// Cmd+C/Cmd+V keep acting on a selected translation). Kept as a one-line
    /// helper so the large body expression stays type-checkable.
    private func refocusSource() {
        SourceFocusRegistry.shared.requestFocus()
    }
}

/// Issue #8: the window content wrapper that sizes the translator window for
/// two panes (~700 pt) or three panes (~1050 pt), depending on whether the AI
/// pane is shown. Kept in this file so the app entry point stays free of AI
/// references.
struct TranslatorWindowContent: View {
    @ObservedObject private var preferences = Preferences.shared
    @StateObject private var aiSettings = AIProviderSettings.shared

    private var aiPaneShown: Bool {
        aiSettings.isConfigured && preferences.aiPaneVisible
    }

    var body: some View {
        TranslatorView()
            .frame(minWidth: AIPaneLayout.twoPaneWidth,
                   idealWidth: AIPaneLayout.width(paneVisible: aiPaneShown),
                   minHeight: 360,
                   idealHeight: 360)
    }
}

/// Issue #8: the third pane of the translator window — the AI translation.
/// Owner feedback (issue #5 iteration): the provider + model line sits
/// underneath the box (next to the privacy line), not above it, so the AI
/// text box aligns with the other two boxes. While waiting: a loading
/// indicator; in sentence mode two stacked labeled sections ("Casual",
/// "Professional"), in word mode a list of alternatives with the usage note
/// inline on the same line (issue #9); each selectable with its own copy
/// button; on error the plain-language
/// message; on empty source a placeholder.
struct AIPaneView: View {
    @ObservedObject var pane: AIPaneViewModel
    let fontSize: Double
    let isSourceEmpty: Bool

    /// The per-section Copy button ("Copied" briefly after copying).
    private func copyButton(for section: AIPaneDisplaySection) -> some View {
        Button(pane.copiedTarget == section.copyTarget ? "Copied" : "Copy") {
            pane.copy(section.copyTarget)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .disabled(pane.text(for: section.copyTarget)?.isEmpty ?? true)
        .help("Copy this part of the AI translation")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .textBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                    )
                // Owner feedback: the AI box's inline text (e.g. the section
                // under "Casual") must align with the other boxes' inline text,
                // so real content (loading, error, sections) starts at the
                // very top of the box. Only the empty-source placeholder sits
                // below an (empty) title row of the same fixed height (24) as
                // the Apple boxes' title rows, so the placeholder stays at
                // the same height as the other boxes' placeholders.
                if pane.isLoading {
                    ProgressView()
                        .scaleEffect(0.7)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = pane.errorMessage {
                    ScrollView {
                        Text(error)
                            .font(.system(size: fontSize))
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                            .padding(8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if isSourceEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {}
                            .frame(height: 24)
                            .padding(.top, 8)
                        Text("AI translation appears here")
                            .font(.system(size: fontSize))
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 8)
                            .padding(.top, 8)
                            .allowsHitTesting(false)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(pane.sections) { section in
                                if section.isWordAlternative {
                                    // Issue #9: a word-mode alternative is one
                                    // compact line — "N. Translation — usage note"
                                    // — with the Copy button on the same row.
                                    HStack(spacing: 4) {
                                        Text(section.inlineLine)
                                            .font(.system(size: fontSize))
                                            .textSelection(.enabled)
                                        Spacer()
                                        copyButton(for: section)
                                    }
                                } else {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 4) {
                                            Text(section.label)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            copyButton(for: section)
                                        }
                                        Text(section.text)
                                            .font(.system(size: fontSize))
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Underneath the box: provider + selected model on the left, the
            // plain-language privacy reminder on the right. Same fixed footer
            // height as the other panes (24), so the boxes end at the same
            // height.
            HStack(spacing: 4) {
                Text(pane.headerLine)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(AIPaneViewModel.privacyLine(provider: pane.providerName))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(height: 24)
        }
    }
}

/// A text pane backed by an `NSTextView` (M6), used for both the editable
/// source box and the read-only, selectable result. It gives exact control
/// over the scrollbar (only shown when the content actually overflows) and
/// uses a fixed `textContainerInset` so the SwiftUI placeholder can be aligned
/// exactly with the text caret.
struct TextPane: NSViewRepresentable {
    @Binding var text: String
    let isEditable: Bool
    let isError: Bool
    @Binding var selectAllSignal: Int
    /// M7 owner acceptance: text size of the pane (follows the preference live).
    let fontSize: Double
    /// Issue #2: continuous spell checking (red underline + right-click
    /// suggestions) via the system spell checker; off for the output pane.
    let isSpellCheckingEnabled: Bool
    /// Issue #2: automatic spelling correction while typing (default off).
    let isAutocorrectionEnabled: Bool
    /// Issue #2: spell-check language; nil means the system detects the
    /// language automatically ("Automatic by Language").
    let spellCheckLanguage: String?
    /// Issue #13: when true, this pane's text view is the focus target — it
    /// registers with the SourceFocusRegistry so the box can be focused on
    /// request (window open/raise, after button/dropdown use). Only the
    /// source box sets this. (var, not let: a defaulted let would be left out
    /// of the memberwise initializer.)
    var isFocusTarget: Bool = false

    /// Fixed text inset — the placeholder in the SwiftUI overlay uses the same
    /// offsets, so placeholder and caret line up exactly.
    static let textInset = NSSize(width: 8, height: 8)

    final class Coordinator: NSObject, NSTextViewDelegate, @unchecked Sendable {
        var lastSignal = 0
        var textBinding: Binding<String>?

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            textBinding?.wrappedValue = textView.string
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        // Issue #13: the focus target (source box) uses a text view that
        // reports its window attachment to the SourceFocusRegistry.
        let textView: NSTextView = isFocusTarget ? SourceFocusTextView() : NSTextView()
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.isRichText = false
        textView.font = NSFont.systemFont(ofSize: fontSize)
        textView.textContainerInset = Self.textInset
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        textView.autoresizingMask = [.width, .height]
        textView.delegate = context.coordinator
        context.coordinator.textBinding = $text
        // Issue #2: system spell checker (red underline + context-menu
        // corrections) and optional autocorrection, applied to this pane.
        textView.isContinuousSpellCheckingEnabled = isSpellCheckingEnabled
        textView.isAutomaticSpellingCorrectionEnabled = isAutocorrectionEnabled
        applySpellCheckLanguage(to: textView)
        let scrollView = NSScrollView()
        // M6 acceptance: no scrollbar while the text fits — scrollers
        // auto-hide, there is no horizontal scroller at all, and the vertical
        // scroller is only enabled when the content actually overflows.
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.documentView = textView
        return scrollView
    }

    /// The text attribute the system spell checker reads the language from
    /// (the raw value of AppKit's NSLanguageAttributeName).
    private static let languageAttribute = NSAttributedString.Key(rawValue: "NSLanguage")

    /// Issue #2: sets the spell-check language of the pane. The text system
    /// passes the language attribute of the text to the system spell checker,
    /// so marking the whole content (and the typing attributes, for text typed
    /// afterwards) with the language makes spell checking use it. Removing the
    /// attribute leaves the system in "Automatic by Language" mode.
    private func applySpellCheckLanguage(to textView: NSTextView) {
        let range = NSRange(location: 0, length: textView.string.utf16.count)
        if let language = spellCheckLanguage {
            textView.typingAttributes[Self.languageAttribute] = language
            textView.textStorage?.addAttribute(Self.languageAttribute, value: language, range: range)
        } else {
            textView.typingAttributes.removeValue(forKey: Self.languageAttribute)
            textView.textStorage?.removeAttribute(Self.languageAttribute, range: range)
        }
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != text { textView.string = text }
        textView.isEditable = isEditable
        textView.font = NSFont.systemFont(ofSize: fontSize)
        textView.textColor = isError ? .systemRed : .labelColor
        // Issue #2: the toggles and the spell-check language apply live,
        // without restarting the app. Applied after the string is set, because
        // assigning `string` resets the text storage's attributes.
        textView.isContinuousSpellCheckingEnabled = isSpellCheckingEnabled
        textView.isAutomaticSpellingCorrectionEnabled = isAutocorrectionEnabled
        applySpellCheckLanguage(to: textView)
        // Scrollbar only when the content is taller than the visible area.
        let usedHeight = textView.layoutManager?.usedRect(for: textView.textContainer!).height ?? 0
        let visibleHeight = scrollView.contentView.bounds.height
        scrollView.hasVerticalScroller = usedHeight > visibleHeight + 1
        if selectAllSignal != context.coordinator.lastSignal {
            context.coordinator.lastSignal = selectAllSignal
            textView.selectAll(nil)
            // Make the result the first responder so Cmd+C copies the selection.
            if let window = scrollView.window {
                window.makeFirstResponder(textView)
            }
        }
    }
}

/// Invisible view that restores the translator window's saved frame when the
/// window appears and saves the frame whenever the user moves or resizes it
/// (M6: window position memory).
struct WindowGeometryObserver: NSViewRepresentable {
    let store: WindowFrameStore

    final class Coordinator: @unchecked Sendable {
        private var observers: [NSObjectProtocol] = []
        private var didRestore = false

        func attach(view: NSView, store: WindowFrameStore) {
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let window = view?.window, !self.didRestore else { return }
                self.didRestore = true
                if let frame = store.load(), Self.isOnScreen(frame) {
                    window.setFrame(frame, display: true, animate: false)
                }
                let center = NotificationCenter.default
                self.observers = [
                    center.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main) { _ in
                        store.save(MainActor.assumeIsolated { window.frame })
                    },
                    center.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main) { _ in
                        store.save(MainActor.assumeIsolated { window.frame })
                    },
                ]
            }
        }

        deinit {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
        }

        /// A restored frame is only applied when it intersects a visible screen,
        /// so a disconnected monitor cannot push the window off-screen.
        static func isOnScreen(_ frame: CGRect) -> Bool {
            NSScreen.screens.contains(where: {
                let overlap = $0.visibleFrame.intersection(frame)
                return !overlap.isNull && overlap.width * overlap.height > 0
            })
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.attach(view: view, store: store)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

#Preview {
    TranslatorView()
        .frame(width: 700, height: 360)
}
