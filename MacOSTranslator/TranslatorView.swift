import SwiftUI
import AppKit

/// The translator window: source and target language dropdowns on top with a
/// swap button between them, two equal panes below — editable source text on
/// the left (footer: detected language + character count + Translate button),
/// the translation on the right (footer: Copy button). M6 polish: the swap
/// button, Copy button, auto-selected result after a shortcut-triggered
/// translation, remembered window position, character count, and clear error
/// states (unsupported language, missing model, missing permission hint).
struct TranslatorView: View {
    @StateObject private var viewModel = TranslatorViewModel(
        service: SystemTranslationService(),
        preferences: .shared,
        clipboard: SystemClipboardWriter(),
        isAccessibilityGranted: { AccessibilityTrust.isTrusted() }
    )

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

            HStack(spacing: 12) {
                Picker("Source language", selection: $viewModel.sourceLanguage) {
                    Text("Detect language").tag(SupportedLanguage?.none)
                    ForEach(SupportedLanguage.all) { language in
                        Text(language.name).tag(SupportedLanguage?.some(language))
                    }
                }
                .frame(maxWidth: .infinity)

                // M6 acceptance: when a fixed source language is active (e.g.
                // after a swap), offer a small control to switch back to
                // auto-detect. Auto-detect remains the default mode.
                if viewModel.sourceLanguage != nil {
                    Button("Auto") {
                        viewModel.enableAutoDetect()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Detect language automatically")
                }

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
            }

            HSplitView {
                VStack(alignment: .leading, spacing: 4) {
                    // M6 acceptance: the source input looks like a proper text
                    // editor — a clearly visible editable area with padding
                    // and a placeholder when empty.
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .textBackgroundColor))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                            )
                        TextEditor(text: $viewModel.sourceText)
                            .font(.body)
                            .scrollContentBackground(.hidden)
                            .padding(4)
                        if viewModel.sourceText.isEmpty {
                            Text("Type or paste text to translate…")
                                .font(.body)
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 11)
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
                        Button("Translate") {
                            Task { await viewModel.translateNow() }
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                }
                .frame(minWidth: 0)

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
                        SelectableResultView(text: output, isError: isError,
                                             selectAllSignal: $viewModel.selectResultSignal)
                    }
                    HStack {
                        Spacer()
                        // M6: Copy button — puts the translation on the clipboard.
                        Button(viewModel.copyConfirmation ? "Copied" : "Copy") {
                            viewModel.copyTranslation()
                        }
                        .disabled(viewModel.translation.isEmpty)
                    }
                }
                .frame(minWidth: 0)
            }

            // M6: remembers the window position across launches.
            WindowGeometryObserver(store: WindowFrameStore())
                .frame(width: 0, height: 0)
        }
        .padding(8)
    }
}

/// Read-only but selectable text pane for the translation (M6), backed by an
/// `NSTextView` so the result can be selected programmatically — after a
/// shortcut-triggered translation the whole result is selected, ready to be
/// copied with Cmd+C.
struct SelectableResultView: NSViewRepresentable {
    let text: String
    let isError: Bool
    @Binding var selectAllSignal: Int

    final class Coordinator {
        var lastSignal = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.isRichText = false
        textView.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        textView.textContainerInset = NSSize(width: 4, height: 4)
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        textView.autoresizingMask = [.width]
        let scrollView = NSScrollView()
        // M6 acceptance: no pointless scrollbar when the content fits —
        // scrollers auto-hide, and there is no horizontal scroller at all.
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != text { textView.string = text }
        textView.textColor = isError ? .systemRed : .labelColor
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
                        store.save(window.frame)
                    },
                    center.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main) { _ in
                        store.save(window.frame)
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
