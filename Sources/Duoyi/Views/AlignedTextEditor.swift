import AppKit
import SwiftUI

struct AlignedTextEditor: NSViewRepresentable {
    @Binding var text: String
    let font: NSFont
    let textInset: NSSize
    let autoFocus: Bool

    init(
        text: Binding<String>,
        font: NSFont,
        textInset: NSSize,
        autoFocus: Bool = true
    ) {
        _text = text
        self.font = font
        self.textInset = textInset
        self.autoFocus = autoFocus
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

        let textView = NSTextView(frame: .zero, textContainer: textContainer)
        textView.delegate = context.coordinator
        textView.string = text
        textView.font = font
        textView.textColor = .labelColor
        textView.insertionPointColor = .controlAccentColor
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: NSColor.labelColor
        ]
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

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else {
            return
        }

        context.coordinator.parent = self
        textView.font = font
        textView.textContainerInset = textInset
        textView.textContainer?.lineFragmentPadding = 0
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: NSColor.labelColor
        ]

        if textView.string != text {
            context.coordinator.isApplyingSwiftUIValue = true
            textView.string = text
            context.coordinator.isApplyingSwiftUIValue = false
        }

        guard autoFocus, !context.coordinator.didRequestFocus else {
            return
        }
        context.coordinator.requestFocus(for: textView)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: AlignedTextEditor
        var isApplyingSwiftUIValue = false
        var didRequestFocus = false
        private var focusAttempts = 0

        init(_ parent: AlignedTextEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingSwiftUIValue,
                  let textView = notification.object as? NSTextView else {
                return
            }
            parent.text = textView.string
        }

        func requestFocus(for textView: NSTextView) {
            guard !didRequestFocus, focusAttempts < 4 else {
                return
            }
            focusAttempts += 1

            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView else {
                    return
                }
                if let window = textView.window {
                    window.makeFirstResponder(textView)
                    self.didRequestFocus = true
                    return
                }

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    self.requestFocus(for: textView)
                }
            }
        }
    }
}
