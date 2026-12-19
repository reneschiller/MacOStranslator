import SwiftUI
import AppKit

/// The translator window: source and target language dropdowns on top with a
/// swap button between them, two equal panes below — editable source text on
/// the left (footer: detected language + character count + Clear/Translate
/// buttons), the translation on the right (footer: Copy + History at the
/// bottom-left). M6 polish: the swap
/// button, Copy button, auto-selected result after a shortcut-triggered
/// translation, remembered window position, character count, and clear error
/// states (unsupported language, missing model, missing permission hint).
/// Issue #8 (sub-issue of #5): when an AI provider is configured (API key in
/// the Keychain) and the user's toggle is on, a third equal pane on the right
/// shows the AI translation; an "AI" button in the top bar shows/hides it.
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

            // M6 acceptance: symmetric top bar. Both sides are equally
            // flexible and the Auto button occupies a fixed-width slot that is
            // always reserved (invisible in auto-detect mode), so the swap
            // button stays visually centered no matter what.
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Picker("Source language", selection: $viewModel.sourceLanguage) {
                        Text("Detect language").tag(SupportedLanguage?.none)
                        ForEach(SupportedLanguage.all) { language in
                            Text(language.name).tag(SupportedLanguage?.some(language))
                        }
                    }
                    .frame(maxWidth: .infinity)

                    // M6 acceptance: small control to switch back to
                    // auto-detect when a fixed source is active (e.g. after a
                    // swap). The fixed-width slot keeps the swap centered.
                    Button("Auto") {
                        viewModel.enableAutoDetect()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(width: 48)
                    .opacity(viewModel.sourceLanguage == nil ? 0 : 1)
                    .disabled(viewModel.sourceLanguage == nil)
                    .help("Detect language automatically")
                }
                .frame(maxWidth: .infinity)

                // M6: swap button — exchanges source and target language.
                Button {
                    Task { await viewModel.swapLanguages() }
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                }
                .buttonStyle(.borderless)
                .help("Swap languages")

                Picker("Target language", selection: $viewModel.targetLanguage) {
                    ForEach(SupportedLanguage.all) { language in
                        Text(language.name).tag(language)
                    }
                }
                .frame(maxWidth: .infinity)

                // Issue #8: show/hide toggle for the third (AI) pane. Only
                // offered when an AI provider is configured (API key stored);
                // without a key there is no AI UI anywhere.
                if aiPane.isConfigured {
                    Button {
                        aiPane.togglePane()
                    } label: {
                        Label("AI", systemImage: "sparkles")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(aiPane.showsPane ? .accentColor : .gray)
                    .help("Show or hide the AI translation pane")
                }
            }

            // M6 acceptance: explicit, slightly bolder divider between the two
            // panes, with visible spacing between the text boxes and the line.
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    // M6 acceptance: the source input looks like a proper text
                    // editor — a clearly visible editable area, and the
                    // placeholder is aligned exactly with the text caret.
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .textBackgroundColor))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                            )
                        TextPane(text: $viewModel.sourceText,
                                 isEditable: true,
                                 isError: false,
                                 selectAllSignal: .constant(0),
                                 fontSize: paneFontSize,
                                 isSpellCheckingEnabled: preferences.spellCheckingEnabled,
                                 isAutocorrectionEnabled: preferences.autocorrectionEnabled,
                                 spellCheckLanguage: SpellCheckLanguage.forSource(viewModel.sourceLanguage))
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
                        // with it the translation); sits left of Translate.
                        Button("Clear") {
                            viewModel.clearSource()
                        }
                        .disabled(viewModel.sourceText.isEmpty)
                        .help("Clear the source text")
                        Button("Translate") {
                            Task { await viewModel.translateNow() }
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.trailing, 8)

                Rectangle()
                    .fill(Color(nsColor: .separatorColor))
                    .frame(width: 2)

                VStack(alignment: .leading, spacing: 4) {
                    // M6: read-only, selectable result; after a shortcut-triggered
                    // translation the result is selected automatically. Shown in
                    // a matching rounded area so both panes look clean.
                    let isError = viewModel.errorMessage != nil && viewModel.translation.isEmpty
                    let output = viewModel.translation.isEmpty ? (viewModel.errorMessage ?? "") : viewModel.translation
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .textBackgroundColor))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                            )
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
                    }
                    HStack {
                        // M7 owner refinement: Copy sits at the bottom-LEFT of
                        // the translation pane (right of the divider), per the
                        // spec's UI layout (SPEC.md section 4); History goes
                        // right beside it.
                        Button(viewModel.copyConfirmation ? "Copied" : "Copy") {
                            viewModel.copyTranslation()
                        }
                        .disabled(viewModel.translation.isEmpty)
                        .help("Copy the translation to the clipboard")
                        // M7 owner request: History opens from the right pane's
                        // footer, next to Copy.
                        Button {
                            viewModel.showsHistory = true
                        } label: {
                            Label("History", systemImage: "clock.arrow.counterclockwise")
                        }
                        .help("Show recent translations")
                        Spacer()
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.leading, 8)

                // Issue #8: the optional third (AI) pane, separated by the same
                // 2 pt divider. Three equal panes when shown.
                if aiPane.showsPane {
                    Rectangle()
                        .fill(Color(nsColor: .separatorColor))
                        .frame(width: 2)

                    AIPaneView(pane: aiPane,
                               fontSize: paneFontSize,
                               isSourceEmpty: viewModel.sourceText.isEmpty)
                        .frame(maxWidth: .infinity)
                        .padding(.leading, 8)
                }
            }

            // M6: remembers the window position across launches.
            WindowGeometryObserver(store: WindowFrameStore())
                .frame(width: 0, height: 0)
        }
        .padding(8)
        // M7: history sheet with the last 20 translations.
        .sheet(isPresented: $viewModel.showsHistory) {
            HistoryView(viewModel: viewModel)
        }
        // Issue #8: keep the AI pane in sync with the source text and the
        // languages, and re-check whether an API key is stored when the
        // window appears (the key may have been added or removed in
        // Preferences while this window was closed).
        .onAppear {
            aiSettings.refreshHasStoredAPIKey()
            pushInputsToAIPane()
        }
        .onChange(of: viewModel.sourceText) { _ in pushInputsToAIPane() }
        .onChange(of: viewModel.sourceLanguage) { _ in pushInputsToAIPane() }
        .onChange(of: viewModel.targetLanguage) { _ in pushInputsToAIPane() }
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

    /// Issue #8: hands the current source text and languages to the AI pane.
    private func pushInputsToAIPane() {
        aiPane.update(sourceText: viewModel.sourceText,
                      sourceLanguage: viewModel.sourceLanguage ?? viewModel.detectedLanguage,
                      targetLanguage: viewModel.targetLanguage)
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
/// Header line with provider + model; a loading indicator while waiting; in
/// sentence mode two stacked labeled sections ("Casual", "Professional"),
/// in word mode a list of alternatives with usage notes; each selectable with
/// its own copy button; on error the plain-language message; on empty source
/// a placeholder; and a privacy line underneath.
struct AIPaneView: View {
    @ObservedObject var pane: AIPaneViewModel
    let fontSize: Double
    let isSourceEmpty: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Header: provider + selected model, small and unobtrusive.
            Text(pane.headerLine)
                .font(.caption)
                .foregroundStyle(.secondary)

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .textBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                    )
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
                } else if isSourceEmpty {
                    Text("AI translation appears here")
                        .font(.system(size: fontSize))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 8)
                        .padding(.top, 8)
                        .allowsHitTesting(false)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(pane.sections) { section in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 4) {
                                        Text(section.label)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Button(pane.copiedTarget == section.copyTarget ? "Copied" : "Copy") {
                                            pane.copy(section.copyTarget)
                                        }
                                        .buttonStyle(.borderless)
                                        .controlSize(.small)
                                        .disabled(pane.text(for: section.copyTarget)?.isEmpty ?? true)
                                        .help("Copy this part of the AI translation")
                                    }
                                    Text(section.text)
                                        .font(.system(size: fontSize))
                                        .textSelection(.enabled)
                                    if let usage = section.usage {
                                        Text(usage)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                        }
                        .padding(8)
                    }
                }
            }

            // Privacy reminder in plain language, under the third pane.
            Text(AIPaneViewModel.privacyLine(provider: pane.providerName))
                .font(.caption2)
                .foregroundStyle(.secondary)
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
        let textView = NSTextView()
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
