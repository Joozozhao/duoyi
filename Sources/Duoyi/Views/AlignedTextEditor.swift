import AppKit
import SwiftUI

@MainActor
final class ShortcutAwareTextView: NSTextView {
    var isShowingPlaceholder = false
    var autoFocusOnWindowKey = false
    var placeholderText: String = "" {
        didSet {
            if oldValue != placeholderText {
                needsDisplay = true
            }
        }
    }
    var onCopyAll: (() -> Void)?
    var onSubmit: (() -> Void)?
    var onEscape: (() -> Void)?

    private var windowKeyObserver: NSObjectProtocol?

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if isEditable, string.isEmpty, !hasMarkedText(), !placeholderText.isEmpty {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font ?? NSFont.systemFont(ofSize: 15),
                .foregroundColor: NSColor.tertiaryLabelColor
            ]
            let origin = NSPoint(
                x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0),
                y: textContainerInset.height
            )
            (placeholderText as NSString).draw(at: origin, withAttributes: attributes)
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if window !== newWindow {
            removeWindowKeyObserver()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeWindowKeyObserver()
        guard autoFocusOnWindowKey, let window else { return }

        windowKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.focusIfAppropriate()
            }
        }

        if window.isKeyWindow {
            DispatchQueue.main.async { [weak self] in
                self?.focusIfAppropriate()
            }
        }
    }

    func focusNow() {
        guard let window else { return }
        window.makeFirstResponder(self)
    }

    private func focusIfAppropriate() {
        guard autoFocusOnWindowKey, let window else { return }
        if !(window.firstResponder is ShortcutAwareTextView) {
            window.makeFirstResponder(self)
        }
    }

    private func removeWindowKeyObserver() {
        if let observer = windowKeyObserver {
            NotificationCenter.default.removeObserver(observer)
            windowKeyObserver = nil
        }
    }

    func applyTemporaryHighlights(_ ranges: [HighlightRange]) {
        guard let layoutManager, !hasMarkedText() else { return }
        let fullLength = (string as NSString).length
        let fullRange = NSRange(location: 0, length: fullLength)

        layoutManager.removeTemporaryAttribute(.underlineStyle, forCharacterRange: fullRange)
        layoutManager.removeTemporaryAttribute(.underlineColor, forCharacterRange: fullRange)
        layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: fullRange)

        guard !ranges.isEmpty, fullLength > 0 else { return }

        let attributes: [NSAttributedString.Key: Any] = [
            .underlineStyle: NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue,
            .underlineColor: NSColor(srgbRed: 0.22, green: 0.45, blue: 0.92, alpha: 0.65),
            .backgroundColor: NSColor(srgbRed: 0.22, green: 0.45, blue: 0.92, alpha: 0.09)
        ]

        for range in ranges {
            guard range.location >= 0,
                  range.length > 0,
                  range.location + range.length <= fullLength else {
                continue
            }
            layoutManager.addTemporaryAttributes(attributes, forCharacterRange: range.nsRange)
        }
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53, flags.isEmpty, !hasMarkedText(), let onEscape {
            onEscape()
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if !hasMarkedText(), let onEscape {
            onEscape()
            return
        }
        super.cancelOperation(sender)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased()

        if flags == .command {
            if (event.keyCode == 36 || event.keyCode == 76), !hasMarkedText(), let onSubmit {
                onSubmit()
                return true
            }

            switch key {
            case "c":
                if selectedRange().length > 0 {
                    copy(nil)
                    return true
                }
                if !isEditable, !isShowingPlaceholder, !string.isEmpty {
                    onCopyAll?()
                    return true
                }
            case "a":
                if !isShowingPlaceholder, !string.isEmpty {
                    selectAll(nil)
                    return true
                }
            case "v":
                if isEditable {
                    pasteAsPlainText(nil)
                    return true
                }
            case "x":
                if isEditable, selectedRange().length > 0 {
                    cut(nil)
                    return true
                }
            case "z":
                if isEditable, undoManager?.canUndo == true {
                    undoManager?.undo()
                    return true
                }
            default:
                break
            }
        } else if flags == [.command, .shift], key == "z", isEditable {
            if undoManager?.canRedo == true {
                undoManager?.redo()
                return true
            }
        }

        return super.performKeyEquivalent(with: event)
    }
}

struct AlignedTextEditor: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let textRevision: Int
    let font: NSFont
    let lineSpacing: CGFloat
    let textInset: NSSize
    let autoFocus: Bool
    let focusTrigger: Int
    let highlightedRanges: [HighlightRange]
    let onSubmit: (() -> Void)?
    let onEscape: (() -> Void)?

    init(
        text: Binding<String>,
        placeholder: String = "",
        textRevision: Int = 0,
        font: NSFont,
        lineSpacing: CGFloat = 4,
        textInset: NSSize,
        autoFocus: Bool = true,
        focusTrigger: Int = 0,
        highlightedRanges: [HighlightRange] = [],
        onSubmit: (() -> Void)? = nil,
        onEscape: (() -> Void)? = nil
    ) {
        _text = text
        self.placeholder = placeholder
        self.textRevision = textRevision
        self.font = font
        self.lineSpacing = lineSpacing
        self.textInset = textInset
        self.autoFocus = autoFocus
        self.focusTrigger = focusTrigger
        self.highlightedRanges = highlightedRanges
        self.onSubmit = onSubmit
        self.onEscape = onEscape
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay

        let textContainer = NSTextContainer(
            size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        )
        textContainer.widthTracksTextView = true
        textContainer.lineFragmentPadding = 0

        let layoutManager = NSLayoutManager()
        layoutManager.addTextContainer(textContainer)

        let textStorage = NSTextStorage()
        textStorage.addLayoutManager(layoutManager)

        let textView = ShortcutAwareTextView(frame: .zero, textContainer: textContainer)
        textView.delegate = context.coordinator
        textView.autoFocusOnWindowKey = autoFocus
        textView.placeholderText = placeholder
        textView.onSubmit = onSubmit
        textView.onEscape = onEscape
        textView.font = font
        textView.textColor = .labelColor
        textView.insertionPointColor = .controlAccentColor

        let paragraphStyle = makeParagraphStyle()
        textView.defaultParagraphStyle = paragraphStyle
        textView.typingAttributes = makeTypingAttributes(paragraphStyle: paragraphStyle)

        if !text.isEmpty {
            let attributed = NSAttributedString(
                string: text,
                attributes: makeTypingAttributes(paragraphStyle: paragraphStyle)
            )
            textView.textStorage?.setAttributedString(attributed)
        }

        textView.textContainerInset = textInset
        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )

        textView.applyTemporaryHighlights(highlightedRanges)
        context.coordinator.lastAppliedRevision = textRevision
        context.coordinator.lastFont = font
        context.coordinator.lastLineSpacing = lineSpacing
        context.coordinator.lastTextInset = textInset
        context.coordinator.lastRenderedHighlights = highlightedRanges
        context.coordinator.lastFocusTrigger = focusTrigger

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? ShortcutAwareTextView else {
            return
        }

        let coordinator = context.coordinator
        coordinator.parent = self
        textView.autoFocusOnWindowKey = autoFocus
        textView.placeholderText = placeholder
        textView.onSubmit = onSubmit
        textView.onEscape = onEscape

        let styleChanged =
            coordinator.lastFont != font ||
            coordinator.lastLineSpacing != lineSpacing ||
            coordinator.lastTextInset != textInset

        let attributes = makeTypingAttributes(paragraphStyle: makeParagraphStyle())

        if styleChanged, !textView.hasMarkedText() {
            let paragraphStyle = makeParagraphStyle()
            textView.font = font
            textView.textContainerInset = textInset
            textView.textContainer?.lineFragmentPadding = 0
            textView.defaultParagraphStyle = paragraphStyle
            textView.typingAttributes = makeTypingAttributes(paragraphStyle: paragraphStyle)
            coordinator.lastFont = font
            coordinator.lastLineSpacing = lineSpacing
            coordinator.lastTextInset = textInset
        }

        // Only replace textStorage on explicit programmatic updates (clear/swap/paste/merge/history/clamp).
        // Never overwrite textView during user typing or active IME composition.
        var didUpdateText = false
        if textRevision != coordinator.lastAppliedRevision {
            coordinator.lastAppliedRevision = textRevision
            if textView.string != text || textView.hasMarkedText() {
                coordinator.isApplyingSwiftUIValue = true
                textView.unmarkText()
                let attributed = NSAttributedString(string: text, attributes: attributes)
                textView.textStorage?.setAttributedString(attributed)
                let endPosition = (text as NSString).length
                textView.setSelectedRange(NSRange(location: endPosition, length: 0))
                textView.needsDisplay = true
                coordinator.isApplyingSwiftUIValue = false
                didUpdateText = true
            }
        }

        if !textView.hasMarkedText(),
           (didUpdateText || coordinator.lastRenderedHighlights != highlightedRanges) {
            textView.applyTemporaryHighlights(highlightedRanges)
            coordinator.lastRenderedHighlights = highlightedRanges
        }

        if focusTrigger != coordinator.lastFocusTrigger {
            coordinator.lastFocusTrigger = focusTrigger
            DispatchQueue.main.async { [weak textView] in
                textView?.focusNow()
            }
        }
    }

    private func makeParagraphStyle() -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        return style
    }

    private func makeTypingAttributes(paragraphStyle: NSParagraphStyle) -> [NSAttributedString.Key: Any] {
        [
            .font: font,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraphStyle
        ]
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: AlignedTextEditor
        var isApplyingSwiftUIValue = false
        var lastAppliedRevision = 0
        var lastFont: NSFont?
        var lastLineSpacing: CGFloat = 0
        var lastTextInset: NSSize = .zero
        var lastRenderedHighlights: [HighlightRange] = []
        var lastFocusTrigger = 0

        init(_ parent: AlignedTextEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingSwiftUIValue,
                  let textView = notification.object as? NSTextView else {
                return
            }
            textView.needsDisplay = true
            // Do not push uncommitted IME composition text to SwiftUI; wait for final commit.
            guard !textView.hasMarkedText() else {
                return
            }
            let updated = textView.string
            if parent.text != updated {
                parent.text = updated
            }
        }
    }
}
