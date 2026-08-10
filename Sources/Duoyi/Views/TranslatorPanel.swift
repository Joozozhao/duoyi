import AppKit
import SwiftUI
@preconcurrency import Translation

struct TranslatorPanel: View {
    @Bindable var store: TranslationStore
    let appearance: AppAppearance
    @AppStorage("autoTranslate") private var autoTranslate = true
    @Environment(\.colorScheme) private var colorScheme
    private let sourceTextInset = NSSize(width: 4, height: 7)

    init(store: TranslationStore, appearance: AppAppearance) {
        self.store = store
        self.appearance = appearance
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            editorArea
            Divider()
            footer
        }
        .frame(minWidth: 500, idealWidth: 510, maxWidth: 620, minHeight: 380, idealHeight: 400, maxHeight: 500)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.quaternary, lineWidth: 1)
        }
        .padding(5)
        .background {
            WindowAppearanceSynchronizer(appearance: appearance)
                .allowsHitTesting(false)
        }
        .translationTask(store.translationConfiguration) { session in
            guard let requestID = store.activeRequestID,
                  let text = store.activeRequestText else {
                return
            }
            store.markTranslationInProgress(requestID: requestID)

            do {
                let response = try await session.translate(text)
                store.finishTranslation(response.targetText, requestID: requestID)
            } catch is CancellationError {
                return
            } catch {
                let message = TranslationStore.message(for: error)
                store.finishTranslationFailure(message, requestID: requestID)
            }
        }
        .onChange(of: store.sourceText) { _, _ in
            store.handleSourceChanged(autoTranslate: autoTranslate)
        }
        .onChange(of: autoTranslate) { _, isEnabled in
            store.handleAutoTranslateChanged(isEnabled: isEnabled)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Button {
                NSApp.keyWindow?.orderOut(nil)
            } label: {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("收起翻译器")
            .accessibilityLabel("收起翻译器")

            HStack(spacing: 6) {
                Image(systemName: "character.bubble")
                    .foregroundStyle(Color.accentColor)
                Text("双译")
                    .font(.headline)
            }

            Spacer(minLength: 12)

            Menu {
                ForEach(TranslationDirection.allCases) { direction in
                    Button(direction.menuTitle) {
                        store.chooseDirection(direction, autoTranslate: autoTranslate)
                    }
                }
                Divider()
                Button("自动识别中英文") {
                    store.useAutomaticDirection(autoTranslate: autoTranslate)
                }
            } label: {
                HStack(spacing: 4) {
                    Text(store.isUsingAutomaticDetection ? "自动识别" : store.activeDirection.menuTitle)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .help("选择翻译方向")
            .accessibilityLabel("选择翻译方向")

            Button {
                store.swapLanguages()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(.borderless)
            .help("交换语言（Command-Shift-X）")
            .accessibilityLabel("交换语言")

            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 14, weight: .medium))
            }
            .buttonStyle(.borderless)
            .help("设置")
            .accessibilityLabel("设置")
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
    }

    private var editorArea: some View {
        HStack(spacing: 0) {
            sourcePane
            Divider()
            translationPane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sourcePane: some View {
        VStack(alignment: .leading, spacing: 8) {
            paneHeading(
                title: store.sourceLabel,
                detail: store.isUsingAutomaticDetection ? "自动检测" : "手动方向"
            )

            ZStack(alignment: .topLeading) {
                if store.sourceText.isEmpty {
                    Text(store.sourcePlaceholder)
                        .font(.system(size: 15))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 7)
                        .padding(.leading, 4)
                        .allowsHitTesting(false)
                }

                AlignedTextEditor(
                    text: $store.sourceText,
                    font: .systemFont(ofSize: 15),
                    textInset: sourceTextInset
                )
                    .accessibilityLabel("待翻译的\(store.sourceLabel)文本")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(editorFill)
    }

    private var translationPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            paneHeading(
                title: store.targetLabel,
                detail: "译文"
            )

            ScrollView {
                Text(store.translatedText.isEmpty ? store.targetPlaceholder : store.translatedText)
                    .font(.system(size: 15))
                    .foregroundStyle(store.translatedText.isEmpty ? .tertiary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .padding(.top, 7)
                    .padding(.leading, sourceTextInset.width)
            }
            .accessibilityLabel("\(store.targetLabel)译文")
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(editorFill.opacity(colorScheme == .dark ? 0.72 : 0.82))
    }

    private func paneHeading(title: String, detail: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    private var footer: some View {
        HStack(spacing: 9) {
            Image(systemName: store.status.symbolName)
                .foregroundStyle(statusColor)
                .symbolEffect(.pulse, options: .repeating, isActive: isWorking)
                .accessibilityHidden(true)
            Text(store.status.message)
                .font(.system(size: 13))
                .foregroundStyle(statusColor)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(-1)

            Divider()
                .frame(height: 16)

            Text("\(store.characterCount) / \(store.characterLimit) 字符")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)

            Spacer()

            Button("翻译") {
                store.submitTranslation()
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!store.hasInput)
            .help("立即翻译（Command-Return）")

            Button {
                store.speakTranslation()
            } label: {
                Image(systemName: "speaker.wave.2")
            }
            .buttonStyle(.borderless)
            .disabled(store.translatedText.isEmpty)
            .help("朗读译文")
            .accessibilityLabel("朗读译文")

            Button {
                store.copyTranslation()
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .disabled(store.translatedText.isEmpty)
            .help("复制译文（Command-Shift-C）")
            .accessibilityLabel("复制译文")

            ShareLink(item: store.translatedText) {
                Image(systemName: "square.and.arrow.up")
            }
            .buttonStyle(.borderless)
            .disabled(store.translatedText.isEmpty)
            .help("分享译文")
            .accessibilityLabel("分享译文")

            Button {
                store.clear()
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .disabled(!store.hasInput && store.translatedText.isEmpty)
            .help("清空")
            .accessibilityLabel("清空")
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
    }

    private var editorFill: Color {
        colorScheme == .dark
            ? Color.accentColor.opacity(0.13)
            : Color(red: 0.92, green: 0.98, blue: 0.99)
    }

    private var isWorking: Bool {
        switch store.status {
        case .checkingAvailability, .awaitingLanguageDownload, .translating:
            true
        default:
            false
        }
    }

    private var statusColor: Color {
        switch store.status {
        case .completed:
            .green
        case .copied:
            .blue
        case .failed:
            .red
        case .checkingAvailability, .awaitingLanguageDownload, .translating:
            .orange
        case .idle:
            .secondary
        }
    }
}
