import AppKit
import SwiftUI
@preconcurrency import Translation

struct TranslatorPanel: View {
    @Bindable var store: TranslationStore
    let appearance: AppAppearance
    let isPinnedWindow: Bool
    @AppStorage("autoTranslate") private var autoTranslate = true
    @AppStorage(TranslationEngine.storageKey) private var engineRawValue = TranslationEngine.local.rawValue
    @AppStorage(TranslationEngine.showPhoneticsStorageKey) private var showPhonetics = true
    @AppStorage(TranslationEngine.showAlternativesStorageKey) private var showAlternatives = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    private let editorTextInset = NSSize(width: 8, height: 10)
    private let editorLineSpacing: CGFloat = 5

    init(store: TranslationStore, appearance: AppAppearance, isPinnedWindow: Bool = false) {
        self.store = store
        self.appearance = appearance
        self.isPinnedWindow = isPinnedWindow
    }

    private var theme: DuoyiTheme { DuoyiTheme(colorScheme: colorScheme) }

    private var selectedEngine: TranslationEngine {
        TranslationEngine(rawValue: engineRawValue) ?? .local
    }

    private var escapeDismissHandler: (() -> Void)? {
        isPinnedWindow ? nil : { NSApp.keyWindow?.orderOut(nil) }
    }

    private var compactDirectionLabel: String {
        let pair = store.activeDirection == .chineseToEnglish ? "中 → 英" : "英 → 中"
        return store.isUsingAutomaticDetection ? "自动 · \(pair)" : pair
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            editorArea
            footer
        }
        .frame(
            minWidth: 560,
            idealWidth: 600,
            maxWidth: isPinnedWindow ? 920 : 760,
            minHeight: 430,
            idealHeight: 480,
            maxHeight: isPinnedWindow ? 780 : 640
        )
        .background {
            ZStack {
                Rectangle().fill(.ultraThickMaterial)
                theme.windowTint
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: DuoyiTheme.windowRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DuoyiTheme.windowRadius, style: .continuous)
                .strokeBorder(theme.windowStroke, lineWidth: 1)
        }
        .padding(6)
        .background {
            WindowAppearanceSynchronizer(
                appearance: appearance,
                isPinnedWindow: isPinnedWindow,
                initialFrameProvider: isPinnedWindow ? { store.consumePendingPinnedWindowFrame() } : nil,
                onWindowWillClose: isPinnedWindow ? {
                    if store.isPinned {
                        store.isPinned = false
                    }
                } : nil
            )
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
        .onChange(of: engineRawValue) { _, _ in
            store.handleEngineChanged(autoTranslate: autoTranslate)
        }
        .onChange(of: showPhonetics) { _, isEnabled in
            store.handleShowPhoneticsChanged(isEnabled)
        }
        .onChange(of: showAlternatives) { _, isEnabled in
            store.handleShowAlternativesChanged(isEnabled)
        }
    }

    // MARK: - Toolbar (3 Balanced Zones)

    private var toolbar: some View {
        HStack(spacing: 8) {
            // Left: Brand + Engine Selector
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    ZStack {
                        RoundedRectangle(cornerRadius: DuoyiTheme.controlRadius, style: .continuous)
                            .fill(theme.accentSoftFill)
                            .frame(width: 22, height: 22)
                        Image(systemName: "character.bubble.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.brandAccent)
                    }
                    Text("双译")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                }

                engineMenu
            }

            Spacer(minLength: 8)

            // Center: Unified Language Direction Capsule
            directionCapsule

            Spacer(minLength: 8)

            // Right: Utility Icon Cluster
            HStack(spacing: 3) {
                if !store.recentHistory.isEmpty {
                    historyMenu
                }

                pinButton

                settingsMenu

                HoverIconButton(
                    systemName: "xmark",
                    size: 26,
                    iconSize: 11,
                    iconWeight: .semibold,
                    helpText: isPinnedWindow ? "关闭悬浮窗并回到菜单栏" : "收起翻译器（Esc）",
                    accessibilityText: isPinnedWindow ? "关闭悬浮窗" : "收起翻译器"
                ) {
                    if isPinnedWindow {
                        store.isPinned = false
                        dismissWindow(id: TranslatorWindowID.pinned)
                    } else {
                        NSApp.keyWindow?.orderOut(nil)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
    }

    private var directionCapsule: some View {
        HStack(spacing: 2) {
            Menu {
                ForEach(TranslationDirection.allCases) { direction in
                    Button {
                        store.chooseDirection(direction, autoTranslate: autoTranslate)
                    } label: {
                        if !store.isUsingAutomaticDetection && store.activeDirection == direction {
                            Label(direction.menuTitle, systemImage: "checkmark")
                        } else {
                            Text(direction.menuTitle)
                        }
                    }
                }
                Divider()
                Button {
                    store.useAutomaticDirection(autoTranslate: autoTranslate)
                } label: {
                    if store.isUsingAutomaticDetection {
                        Label("自动识别中英文", systemImage: "checkmark")
                    } else {
                        Text("自动识别中英文")
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(compactDirectionLabel)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.leading, 9)
                .padding(.trailing, 6)
                .frame(height: 24)
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("选择翻译方向")
            .accessibilityLabel("选择翻译方向")

            Rectangle()
                .fill(theme.hairline)
                .frame(width: 1, height: 12)

            HoverIconButton(
                systemName: "arrow.left.arrow.right",
                size: 24,
                iconSize: 10.5,
                iconWeight: .semibold,
                helpText: "交换语言（Command-Shift-X）",
                accessibilityText: "交换语言"
            ) {
                store.swapLanguages(autoTranslate: autoTranslate)
            }
            .padding(.trailing, 2)
        }
        .frame(height: 26)
        .background(
            Capsule(style: .continuous)
                .fill(theme.pillFill)
        )
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(theme.hairline, lineWidth: 1)
        }
    }

    private var engineMenu: some View {
        Menu {
            ForEach(TranslationEngine.allCases) { engine in
                Button {
                    engineRawValue = engine.rawValue
                } label: {
                    if selectedEngine == engine {
                        Label(engine.menuTitle, systemImage: "checkmark")
                    } else {
                        Text(engine.menuTitle)
                    }
                }
            }

            Divider()

            Button {
                showPhonetics.toggle()
            } label: {
                if showPhonetics {
                    Label("显示音标与拼音", systemImage: "checkmark")
                } else {
                    Text("显示音标与拼音")
                }
            }

            Button {
                showAlternatives.toggle()
            } label: {
                if showAlternatives {
                    Label("显示更多译法与释义", systemImage: "checkmark")
                } else {
                    Text("显示更多译法与释义")
                }
            }
        } label: {
            HoverCapsuleMenuLabel(
                systemName: selectedEngine.symbolName,
                title: selectedEngine.shortTitle,
                isEmphasized: selectedEngine != .local
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("切换翻译引擎、音标或多译法显示")
        .accessibilityLabel("切换翻译引擎，当前为\(selectedEngine.title)")
    }

    private var historyMenu: some View {
        Menu {
            ForEach(store.recentHistory) { item in
                Button {
                    store.restoreHistoryItem(item)
                } label: {
                    Text(item.previewTitle)
                }
            }

            Divider()

            Button("清空历史记录", role: .destructive) {
                store.clearHistory()
            }
        } label: {
            HoverIconMenuLabel(systemName: "clock.arrow.circlepath")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("最近翻译记录（\(store.recentHistory.count)）")
        .accessibilityLabel("最近翻译记录")
    }

    private var pinButton: some View {
        HoverIconButton(
            systemName: store.isPinned ? "pin.fill" : "pin",
            size: 26,
            iconSize: 12,
            isActive: store.isPinned,
            activeColor: theme.brandAccent,
            helpText: store.isPinned ? "取消置顶，回到菜单栏弹窗" : "置顶悬浮窗，切换应用时不自动收起",
            accessibilityText: store.isPinned ? "取消置顶" : "置顶悬浮窗"
        ) {
            if isPinnedWindow || store.isPinned {
                store.isPinned = false
                dismissWindow(id: TranslatorWindowID.pinned)
            } else {
                let currentMenuWindow = NSApp.keyWindow
                store.pendingPinnedWindowFrame = currentMenuWindow?.frame
                store.isPinned = true
                openWindow(id: TranslatorWindowID.pinned)
                currentMenuWindow?.orderOut(nil)
            }
        }
    }

    private var settingsMenu: some View {
        Menu {
            SettingsLink {
                Label("偏好设置…", systemImage: "gearshape")
            }

            Divider()

            Button(role: .destructive) {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("退出双译", systemImage: "power")
            }
        } label: {
            HoverIconMenuLabel(systemName: "gearshape")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("设置与退出")
        .accessibilityLabel("设置与退出")
    }

    // MARK: - Inset Dual-Pane Container

    private var editorArea: some View {
        HStack(spacing: 0) {
            sourcePane
            Rectangle()
                .fill(theme.hairline)
                .frame(width: 1)
            translationPane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: DuoyiTheme.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DuoyiTheme.cardRadius, style: .continuous)
                .strokeBorder(theme.containerStroke, lineWidth: 1)
        }
        .shadow(color: theme.containerShadow, radius: 8, x: 0, y: 2)
        .padding(.horizontal, 12)
    }

    // MARK: - Source Pane

    private var sourcePane: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Unified Pane Header (36pt)
            HStack(spacing: 6) {
                Text(store.sourceLabel)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Text(store.isUsingAutomaticDetection ? "自动" : "手动")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(
                        Capsule(style: .continuous)
                            .fill(theme.badgeMutedFill)
                    )

                Spacer(minLength: 4)

                if store.sourceText.isEmpty {
                    HoverPillButton(
                        title: "粘贴",
                        systemName: "doc.on.clipboard",
                        helpText: "粘贴剪贴板并翻译（Command-Shift-V）"
                    ) {
                        store.pasteFromClipboard(autoTranslate: autoTranslate)
                    }
                } else {
                    if store.sourceText.hasCollapsibleLineBreaks {
                        HoverPillButton(
                            title: "合并换行",
                            systemName: "text.justify.left",
                            helpText: "合并 PDF 或文档中的多余断行（Command-Shift-M）"
                        ) {
                            store.mergeSourceLineBreaks(autoTranslate: autoTranslate)
                        }
                    }

                    let isSpeakingSource = store.speakingTarget == .source
                    HoverIconButton(
                        systemName: isSpeakingSource ? "stop.circle.fill" : "speaker.wave.2",
                        size: 24,
                        iconSize: 11.5,
                        isActive: isSpeakingSource,
                        activeColor: theme.brandAccent,
                        helpText: isSpeakingSource ? "停止朗读" : "朗读原文",
                        accessibilityText: isSpeakingSource ? "停止朗读原文" : "朗读原文"
                    ) {
                        store.speakSource()
                    }

                    let isSourceCopied = store.copiedItem == .source
                    HoverIconButton(
                        systemName: isSourceCopied ? "checkmark" : "doc.on.doc",
                        size: 24,
                        iconSize: 11,
                        isActive: isSourceCopied,
                        activeColor: theme.confirmedGreen,
                        helpText: isSourceCopied ? "已复制原文" : "复制原文",
                        accessibilityText: isSourceCopied ? "已复制原文" : "复制原文"
                    ) {
                        store.copySource()
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(theme.sourceHeaderTint)

            Rectangle()
                .fill(theme.hairline)
                .frame(height: 1)

            // Editor Body
            ZStack(alignment: .topLeading) {
                if store.sourceText.isEmpty {
                    Text(store.sourcePlaceholder)
                        .font(.system(size: 15))
                        .foregroundStyle(.tertiary)
                        .padding(.top, editorTextInset.height)
                        .padding(.leading, editorTextInset.width)
                        .allowsHitTesting(false)
                }

                AlignedTextEditor(
                    text: $store.sourceText,
                    font: .systemFont(ofSize: 15),
                    lineSpacing: editorLineSpacing,
                    textInset: editorTextInset,
                    autoFocus: true,
                    focusTrigger: store.focusTrigger,
                    highlightedRanges: showPhonetics ? (store.sourcePhonetic?.highlightRanges ?? []) : [],
                    onSubmit: { store.submitTranslation() },
                    onEscape: escapeDismissHandler
                )
                .accessibilityLabel("待翻译的\(store.sourceLabel)文本")
            }
            .padding(.horizontal, 4)

            if showPhonetics, let phonetic = store.sourcePhonetic {
                phoneticDrawer(
                    phonetic,
                    copyItem: .sourcePhonetic,
                    drawerBackground: theme.sourceDrawerSurface,
                    isSpeakingInline: store.speakingTarget == .source,
                    speakLabel: "朗读原文",
                    copyLabel: "复制原文音标",
                    onSpeakInline: { store.speakSource() }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.sourceSurface)
    }

    // MARK: - Translation Pane

    private var translationPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Unified Pane Header (36pt)
            HStack(spacing: 6) {
                Text(store.targetLabel)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Text(selectedEngine == .both ? "双引擎" : "译文")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(theme.brandAccent)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(
                        Capsule(style: .continuous)
                            .fill(theme.accentSoftFill)
                    )

                Spacer(minLength: 4)

                if selectedEngine != .both, !store.translatedText.isEmpty {
                    let isSpeakingTarget = store.speakingTarget == .primaryTranslation
                    HoverIconButton(
                        systemName: isSpeakingTarget ? "stop.circle.fill" : "speaker.wave.2",
                        size: 24,
                        iconSize: 11.5,
                        isActive: isSpeakingTarget,
                        activeColor: theme.brandAccent,
                        helpText: isSpeakingTarget ? "停止朗读" : "朗读译文",
                        accessibilityText: isSpeakingTarget ? "停止朗读译文" : "朗读译文"
                    ) {
                        store.speakTranslation()
                    }

                    let isCopied = store.copiedItem == .translation
                    HoverPillButton(
                        title: isCopied ? "已复制" : "复制",
                        systemName: isCopied ? "checkmark" : "doc.on.doc",
                        isConfirmed: isCopied,
                        helpText: "复制全文译文（Command-Shift-C）",
                        accessibilityText: isCopied ? "已复制译文" : "复制译文"
                    ) {
                        store.copyTranslation()
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(theme.targetHeaderTint)

            Rectangle()
                .fill(theme.hairline)
                .frame(height: 1)

            // Translation Body
            if selectedEngine == .both {
                dualTranslationArea
                    .padding(10)
            } else {
                SelectableTextView(
                    text: store.translatedText,
                    placeholder: store.targetPlaceholder,
                    font: .systemFont(ofSize: 15),
                    lineSpacing: editorLineSpacing,
                    textInset: editorTextInset,
                    highlightedRanges: showPhonetics ? (store.targetPhonetic?.highlightRanges ?? []) : [],
                    onCopyAll: { store.copyTranslation() },
                    onEscape: escapeDismissHandler
                )
                .padding(.horizontal, 4)
                .opacity(store.isPrimaryStale ? 0.52 : 1.0)
                .animation(.easeInOut(duration: 0.16), value: store.isPrimaryStale)
                .accessibilityLabel("\(store.targetLabel)译文")
            }

            if showAlternatives,
               !store.alternativeTranslations.isEmpty || !store.dictionarySenses.isEmpty {
                alternativesDrawer
                    .opacity(store.isPrimaryStale ? 0.52 : 1.0)
                    .animation(.easeInOut(duration: 0.16), value: store.isPrimaryStale)
            }

            if showPhonetics, let phonetic = store.targetPhonetic {
                phoneticDrawer(
                    phonetic,
                    copyItem: .targetPhonetic,
                    drawerBackground: theme.drawerSurface,
                    isSpeakingInline: store.speakingTarget == .primaryTranslation,
                    speakLabel: "朗读译文",
                    copyLabel: "复制译文音标",
                    onSpeakInline: { store.speakTranslation() }
                )
                .opacity(store.isTranslationStale ? 0.52 : 1.0)
                .animation(.easeInOut(duration: 0.16), value: store.isTranslationStale)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.targetSurface)
    }

    // MARK: - Dual Engine Cards

    private var dualTranslationArea: some View {
        VStack(spacing: 8) {
            dualTranslationCard(
                title: "Google 翻译",
                symbolName: "globe",
                badgeTint: theme.googleEngineTint,
                text: store.translatedText,
                placeholder: store.hasInput ? store.status.message : store.targetPlaceholder,
                cardStatus: store.status,
                isStale: store.isPrimaryStale,
                isSpeaking: store.speakingTarget == .primaryTranslation,
                isCopied: store.copiedItem == .translation,
                highlightedRanges: (showPhonetics && !store.translatedText.isEmpty)
                    ? (store.targetPhonetic?.highlightRanges ?? [])
                    : [],
                onSpeak: { store.speakTranslation() },
                onCopy: { store.copyTranslation() }
            )

            dualTranslationCard(
                title: "本地翻译",
                symbolName: "desktopcomputer",
                badgeTint: theme.localEngineTint,
                text: store.secondaryTranslatedText,
                placeholder: store.hasInput ? store.secondaryStatus.message : "macOS 本地译文会显示在这里",
                cardStatus: store.secondaryStatus,
                isStale: store.isSecondaryStale,
                isSpeaking: store.speakingTarget == .secondaryTranslation,
                isCopied: store.copiedItem == .secondaryTranslation,
                highlightedRanges: (showPhonetics && store.translatedText.isEmpty && !store.secondaryTranslatedText.isEmpty)
                    ? (store.targetPhonetic?.highlightRanges ?? [])
                    : [],
                onSpeak: { store.speakSecondaryTranslation() },
                onCopy: { store.copySecondaryTranslation() }
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func dualTranslationCard(
        title: String,
        symbolName: String,
        badgeTint: Color,
        text: String,
        placeholder: String,
        cardStatus: TranslationStatus,
        isStale: Bool,
        isSpeaking: Bool,
        isCopied: Bool,
        highlightedRanges: [HighlightRange],
        onSpeak: @escaping () -> Void,
        onCopy: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: symbolName)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(badgeTint)
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                if case .failed(let message) = cardStatus, text.isEmpty {
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 4)

                if !text.isEmpty {
                    HoverIconButton(
                        systemName: isSpeaking ? "stop.circle.fill" : "speaker.wave.1",
                        size: 22,
                        iconSize: 10.5,
                        isActive: isSpeaking,
                        activeColor: theme.brandAccent,
                        helpText: isSpeaking ? "停止朗读" : "朗读\(title)",
                        accessibilityText: isSpeaking ? "停止朗读\(title)" : "朗读\(title)",
                        action: onSpeak
                    )

                    HoverPillButton(
                        title: isCopied ? "已复制" : "复制",
                        systemName: isCopied ? "checkmark" : "doc.on.doc",
                        isConfirmed: isCopied,
                        helpText: "复制\(title)结果",
                        accessibilityText: isCopied ? "已复制\(title)" : "复制\(title)",
                        action: onCopy
                    )
                }
            }

            SelectableTextView(
                text: text,
                placeholder: placeholder,
                font: .systemFont(ofSize: 14.5),
                lineSpacing: 4,
                textInset: NSSize(width: 2, height: 3),
                highlightedRanges: highlightedRanges,
                onCopyAll: onCopy,
                onEscape: escapeDismissHandler
            )
            .opacity(isStale ? 0.52 : 1.0)
            .animation(.easeInOut(duration: 0.16), value: isStale)
            .accessibilityLabel("\(title)结果")
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: DuoyiTheme.subCardRadius, style: .continuous)
                .fill(theme.subSurface)
        )
        .overlay {
            RoundedRectangle(cornerRadius: DuoyiTheme.subCardRadius, style: .continuous)
                .strokeBorder(theme.subSurfaceBorder, lineWidth: 1)
        }
    }

    // MARK: - Alternatives & Dictionary Senses Drawer

    private var alternativesDrawer: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(theme.hairline)
                .frame(height: 1)

            VStack(alignment: .leading, spacing: 6) {
                Text("更多译法与释义")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(store.alternativeTranslations, id: \.self) { alt in
                            let isCopied = store.copiedItem == .alternative(alt)
                            HStack(alignment: .top, spacing: 8) {
                                PartOfSpeechBadge(label: "备选", isAccent: false)

                                Text(alt)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, 1)

                                HoverIconButton(
                                    systemName: isCopied ? "checkmark" : "doc.on.doc",
                                    size: 22,
                                    iconSize: 10.5,
                                    isActive: isCopied,
                                    activeColor: theme.confirmedGreen,
                                    helpText: isCopied ? "已复制" : "复制此译法"
                                ) {
                                    store.copyText(alt, item: .alternative(alt), status: .copied)
                                }
                            }
                        }

                        ForEach(store.dictionarySenses) { sense in
                            let joinedTerms = sense.terms.joined(separator: "、")
                            let isCopied = store.copiedItem == .sense(sense.id)
                            HStack(alignment: .top, spacing: 8) {
                                PartOfSpeechBadge(label: sense.partOfSpeech, isAccent: true)

                                Text(joinedTerms)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, 1)

                                HoverIconButton(
                                    systemName: isCopied ? "checkmark" : "doc.on.doc",
                                    size: 22,
                                    iconSize: 10.5,
                                    isActive: isCopied,
                                    activeColor: theme.confirmedGreen,
                                    helpText: isCopied ? "已复制" : "复制\(sense.partOfSpeech)释义"
                                ) {
                                    store.copyText(joinedTerms, item: .sense(sense.id), status: .copied)
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 96)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(theme.drawerSurface)
        }
    }

    // MARK: - Phonetic Drawer

    @ViewBuilder
    private func phoneticDrawer(
        _ content: PhoneticContent,
        copyItem: CopiedItem,
        drawerBackground: Color,
        isSpeakingInline: Bool,
        speakLabel: String,
        copyLabel: String,
        onSpeakInline: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(theme.hairline)
                .frame(height: 1)

            switch content {
            case .inline(let text):
                inlinePhoneticBar(
                    text: text,
                    isSpeaking: isSpeakingInline,
                    isCopied: store.copiedItem == copyItem,
                    speakLabel: speakLabel,
                    copyLabel: copyLabel,
                    onSpeak: onSpeakInline,
                    onCopy: { store.copyPhonetic(text, item: copyItem) }
                )
            case .keyWords(let items):
                keyWordPhoneticList(
                    items: items,
                    summary: content.copyableSummary,
                    copyItem: copyItem
                )
            }
        }
        .background(drawerBackground)
    }

    private func inlinePhoneticBar(
        text: String,
        isSpeaking: Bool,
        isCopied: Bool,
        speakLabel: String,
        copyLabel: String,
        onSpeak: @escaping () -> Void,
        onCopy: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 6) {
            HoverIconButton(
                systemName: isSpeaking ? "stop.circle.fill" : "speaker.wave.1",
                size: 22,
                iconSize: 10.5,
                isActive: isSpeaking,
                activeColor: theme.brandAccent,
                helpText: isSpeaking ? "停止朗读" : speakLabel,
                accessibilityText: isSpeaking ? "停止朗读" : speakLabel,
                action: onSpeak
            )

            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            HoverIconButton(
                systemName: isCopied ? "checkmark" : "doc.on.doc",
                size: 22,
                iconSize: 10.5,
                isActive: isCopied,
                activeColor: theme.confirmedGreen,
                helpText: isCopied ? "已复制音标" : copyLabel,
                accessibilityText: isCopied ? "已复制音标" : copyLabel,
                action: onCopy
            )
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private func keyWordPhoneticList(
        items: [KeyWordPhonetic],
        summary: String,
        copyItem: CopiedItem
    ) -> some View {
        let isAllCopied = store.copiedItem == copyItem

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("重点词汇音标（\(items.count)）")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                HoverPillButton(
                    title: isAllCopied ? "已复制" : "复制全部",
                    systemName: isAllCopied ? "checkmark" : "doc.on.doc",
                    isConfirmed: isAllCopied,
                    helpText: "复制全部重点词汇音标"
                ) {
                    store.copyPhonetic(summary, item: copyItem)
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(items) { item in
                        let rowCopyItem = CopiedItem.keyWord(item.id)
                        let isRowCopied = store.copiedItem == rowCopyItem
                        let isSpeakingWord = store.speakingTarget == .word(item.surfaceWord)

                        KeywordPhoneticRow(
                            item: item,
                            isSpeaking: isSpeakingWord,
                            isCopied: isRowCopied,
                            onSpeak: { store.speakWord(item.surfaceWord) },
                            onCopy: {
                                store.copyPhonetic("\(item.displayWord) \(item.compactIPA)", item: rowCopyItem)
                            }
                        )
                    }
                }
            }
            .frame(maxHeight: 92)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Footer Bar (44pt)

    private var footer: some View {
        let currentFooterStatus = store.footerStatus
        let color = statusColor(for: currentFooterStatus)
        let isNearLimit = store.characterCount >= 4_500

        return HStack(spacing: 8) {
            // Left: Status + Character Count
            HStack(spacing: 6) {
                Image(systemName: currentFooterStatus.symbolName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(color)
                    .symbolEffect(.pulse, options: .repeating, isActive: store.isWorking)
                    .accessibilityHidden(true)

                Text(currentFooterStatus.message)
                    .font(.system(size: 12))
                    .foregroundStyle(statusTextColor(for: currentFooterStatus))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)

                Text("·")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.quaternary)

                Text("\(store.characterCount) / \(store.characterLimit)")
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(isNearLimit ? .orange : .secondary)
                    .fixedSize()
            }

            Spacer(minLength: 10)

            // Right: Secondary Actions + Primary Translate CTA
            HStack(spacing: 4) {
                ShareLink(item: store.primaryDisplayTranslation) {
                    HoverShareIconLabel(isDisabled: !store.hasAnyTranslation)
                }
                .buttonStyle(.plain)
                .disabled(!store.hasAnyTranslation)
                .help("分享译文")
                .accessibilityLabel("分享译文")

                HoverIconButton(
                    systemName: "trash",
                    size: 26,
                    iconSize: 12,
                    helpText: "清空",
                    accessibilityText: "清空",
                    isDisabled: !store.hasInput && !store.hasAnyTranslation
                ) {
                    store.clear()
                }

                translatePrimaryButton
                    .padding(.leading, 4)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
    }

    private var translatePrimaryButton: some View {
        Button {
            store.submitTranslation()
        } label: {
            HStack(spacing: 5) {
                Text("翻译")
                    .font(.system(size: 12, weight: .semibold))
                Text("⌘↩")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .opacity(store.hasInput ? 0.85 : 0.65)
            }
            .foregroundStyle(store.hasInput ? Color.white : Color.secondary)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background {
                if store.hasInput {
                    Capsule(style: .continuous)
                        .fill(theme.primaryButtonGradient)
                } else {
                    Capsule(style: .continuous)
                        .fill(theme.pillFill)
                }
            }
            .overlay {
                if store.hasInput {
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(theme.isDark ? 0.16 : 0.22), lineWidth: 0.75)
                }
            }
            .shadow(color: store.hasInput ? theme.primaryButtonShadow : .clear, radius: 5, x: 0, y: 2)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!store.hasInput)
        .help("立即翻译（Command-Return）")
        .accessibilityLabel("立即翻译")
    }

    private func statusColor(for status: TranslationStatus) -> Color {
        switch status {
        case .completed:
            theme.confirmedGreen
        case .partialCompleted:
            theme.warningAmber
        case .copied, .phoneticCopied:
            theme.brandAccent
        case .failed:
            .red
        case .checkingAvailability, .awaitingLanguageDownload, .translating, .translatingOnline, .translatingDual:
            theme.warningAmber
        case .idle, .pendingTranslation, .readyToTranslate:
            .secondary
        }
    }

    private func statusTextColor(for status: TranslationStatus) -> Color {
        switch status {
        case .failed:
            .red
        case .partialCompleted:
            .orange
        default:
            .secondary
        }
    }
}

private struct KeywordPhoneticRow: View {
    let item: KeyWordPhonetic
    let isSpeaking: Bool
    let isCopied: Bool
    let onSpeak: () -> Void
    let onCopy: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var hoverState = State(initialValue: false)
    private var isHovered: Bool {
        get { hoverState.wrappedValue }
        nonmutating set { hoverState.wrappedValue = newValue }
    }

    private var theme: DuoyiTheme { DuoyiTheme(colorScheme: colorScheme) }

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onSpeak) {
                HStack(spacing: 6) {
                    Image(systemName: isSpeaking ? "stop.circle.fill" : "speaker.wave.1")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(theme.brandAccent)
                        .frame(width: 14)

                    Text(item.displayWord)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)

                    Text(item.compactIPA)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)
                }
                .padding(.vertical, 3)
                .padding(.leading, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isSpeaking ? "停止朗读" : "\(item.displayWord)  \(item.fullIPA)（点击朗读）")

            HoverIconButton(
                systemName: isCopied ? "checkmark" : "doc.on.doc",
                size: 22,
                iconSize: 10.5,
                isActive: isCopied,
                activeColor: theme.confirmedGreen,
                helpText: isCopied ? "已复制" : "复制单词与音标",
                action: onCopy
            )
        }
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: DuoyiTheme.controlRadius, style: .continuous)
                .fill(isHovered ? theme.iconHoverFill : .clear)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}
