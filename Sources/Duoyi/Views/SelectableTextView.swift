import AppKit
import SwiftUI

struct SelectableTextView: NSViewRepresentable {
    let text: String
    let placeholder: String
    let font: NSFont
    let lineSpacing: CGFloat
    let textInset: NSSize
    let highlightedRanges: [HighlightRange]
    let onCopyAll: (() -> Void)?
    let onEscape: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    init(
        text: String,
        placeholder: String,
        font: NSFont,
        lineSpacing: CGFloat = 4,
        textInset: NSSize,
        highlightedRanges: [HighlightRange] = [],
        onCopyAll: (() -> Void)? = nil,
        onEscape: (() -> Void)? = nil
    ) {
        self.text = text
        self.placeholder = placeholder
        self.font = font
        self.lineSpacing = lineSpacing
        self.textInset = textInset
        self.highlightedRanges = highlightedRanges
        self.onCopyAll = onCopyAll
        self.onEscape = onEscape
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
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
        textView.isEditable = false
        textView.isSelectable = !text.isEmpty
        textView.isShowingPlaceholder = text.isEmpty
        textView.onCopyAll = onCopyAll
        textView.onEscape = onEscape
        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.usesFindBar = false
        textView.textContainerInset = textInset
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )

        scrollView.documentView = textView
        applyContent(to: textView, coordinator: context.coordinator)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? ShortcutAwareTextView else {
            return
        }

        textView.textContainerInset = textInset
        textView.textContainer?.lineFragmentPadding = 0
        textView.onCopyAll = onCopyAll
        textView.onEscape = onEscape

        let isPlaceholder = text.isEmpty
        let displayText = isPlaceholder ? placeholder : text
        let activeHighlights = isPlaceholder ? [] : highlightedRanges

        let needsContentUpdate =
            context.coordinator.lastRenderedText != displayText ||
            context.coordinator.lastIsPlaceholder != isPlaceholder ||
            context.coordinator.lastColorScheme != colorScheme

        if needsContentUpdate {
            applyContent(to: textView, coordinator: context.coordinator)
        } else if context.coordinator.lastRenderedHighlights != activeHighlights {
            textView.applyTemporaryHighlights(activeHighlights)
            context.coordinator.lastRenderedHighlights = activeHighlights
        }
    }

    private func applyContent(to textView: ShortcutAwareTextView, coordinator: Coordinator) {
        let isPlaceholder = text.isEmpty
        let displayText = isPlaceholder ? placeholder : text
        let activeHighlights = isPlaceholder ? [] : highlightedRanges
        let previousSelection = (!isPlaceholder && coordinator.lastRenderedText == displayText)
            ? textView.selectedRange()
            : nil

        textView.isShowingPlaceholder = isPlaceholder
        textView.isSelectable = !isPlaceholder

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = lineSpacing

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: isPlaceholder ? NSColor.tertiaryLabelColor : NSColor.labelColor,
            .paragraphStyle: paragraphStyle
        ]

        let attributed = NSAttributedString(string: displayText, attributes: attributes)
        textView.textStorage?.setAttributedString(attributed)

        if isPlaceholder {
            textView.setSelectedRange(NSRange(location: 0, length: 0))
        } else if let previousSelection,
                  NSMaxRange(previousSelection) <= (displayText as NSString).length {
            textView.setSelectedRange(previousSelection)
        }

        textView.applyTemporaryHighlights(activeHighlights)

        coordinator.lastRenderedText = displayText
        coordinator.lastIsPlaceholder = isPlaceholder
        coordinator.lastColorScheme = colorScheme
        coordinator.lastRenderedHighlights = activeHighlights
    }

    @MainActor
    final class Coordinator {
        var lastRenderedText: String?
        var lastIsPlaceholder: Bool?
        var lastColorScheme: ColorScheme?
        var lastRenderedHighlights: [HighlightRange] = []
    }
}
