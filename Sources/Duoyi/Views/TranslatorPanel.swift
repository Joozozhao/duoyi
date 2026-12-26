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

    private let editorTextInset = NSSize(width: 10, height: 8)
    private let editorLineSpacing: CGFloat = 5.5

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
        panelChrome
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

    @ViewBuilder
    private var panelChrome: some View {
        let content = VStack(spacing: 0) {
            toolbar
            editorArea
            footer
        }
        .frame(
            minWidth: 576,
            idealWidth: 620,
            maxWidth: isPinnedWindow ? 940 : 780,
            minHeight: 440,
            idealHeight: 495,
            maxHeight: isPinnedWindow ? 800 : 660
        )
        .background {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                theme.windowAmbientWash
            }
        }

        if isPinnedWindow {
            content
                .containerShape(RoundedRectangle(cornerRadius: DuoyiTheme.windowRadius, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: DuoyiTheme.windowRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: DuoyiTheme.windowRadius, style: .continuous)
                        .strokeBorder(theme.windowSpecularStroke, lineWidth: 1)
                }
                .shadow(color: Color.black.opacity(theme.isDark ? 0.42 : 0.16), radius: 18, x: 0, y: 8)
                .padding(6)
        } else {
            // Inside macOS 27 MenuBarExtra(.window), extend full-bleed into the system Liquid Glass popover frame
            content
                .containerShape(RoundedRectangle(cornerRadius: DuoyiTheme.windowRadius, style: .continuous))
        }
    }

    // MARK: - Top Floating Liquid Glass Control Bar (52pt)

    private var toolbar: some View {
        HStack(spacing: 8) {
            // Left: Brand Orb + Title + Liquid Glass Engine Menu
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "character.bubble.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .frame(width: 28, height: 28)
                            .glassEffect(.regular.tint(theme.brandAccent), in: .circle)

                        Text("双译")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                    }

                    engineMenu
                }
            }

            Spacer(minLength: 8)

            // Center: Proximity-Blended Language Direction Pill + Circular Swap Lens
            GlassEffectContainer(spacing: 5) {
                HStack(spacing: 5) {
                    directionMenu

                    GlassCircleButton(
                        systemName: "arrow.left.arrow.right",
                        size: 28,
                        iconSize: 11,
                        iconWeight: .semibold,
                        helpText: "交换语言（Command-Shift-X）",
                        accessibilityText: "交换语言"
                    ) {
                        store.swapLanguages(autoTranslate: autoTranslate)
                    }
                }
            }

            Spacer(minLength: 8)

            // Right: Circular Liquid Glass Utility Cluster
            GlassEffectContainer(spacing: 5) {
                HStack(spacing: 5) {
                    if !store.recentHistory.isEmpty {
                        historyMenu
                    }

                    pinButton

                    settingsMenu

                    GlassCircleButton(
                        systemName: "xmark",
                        size: 28,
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
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
    }

    private var directionMenu: some View {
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
            GlassCapsuleMenuLabel(title: compactDirectionLabel, height: 28)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("选择翻译方向")
        .accessibilityLabel("选择翻译方向")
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
            GlassCapsuleMenuLabel(
                systemName: selectedEngine.symbolName,
                title: selectedEngine.shortTitle,
                height: 28,
                tintColor: selectedEngine != .local ? theme.brandAccent : nil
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
            GlassCircleMenuLabel(systemName: "clock.arrow.circlepath")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("最近翻译记录（\(store.recentHistory.count)）")
        .accessibilityLabel("最近翻译记录")
    }

    private var pinButton: some View {
        GlassCircleButton(
            systemName: store.isPinned ? "pin.fill" : "pin",
            size: 28,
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
            GlassCircleMenuLabel(systemName: "gearshape")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("设置与退出")
        .accessibilityLabel("设置与退出")
    }

    // MARK: - Spatial Dual-Platter Stage

    private var editorArea: some View {
        HStack(spacing: 10) {
            sourcePlatter
            translationColumn
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 12)
    }

    // MARK: - Source Platter (Left)

    private var sourcePlatter: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Floating Platter Header (38pt)
            HStack(spacing: 6) {
                Text(store.sourceLabel)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Text(store.isUsingAutomaticDetection ? "自动" : "手动")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .frame(height: 19)
                    .background(
                        Capsule(style: .continuous)
                            .fill(theme.badgeMutedFill)
                    )

                Spacer(minLength: 4)

                GlassEffectContainer(spacing: 5) {
                    HStack(spacing: 5) {
                        if store.sourceText.isEmpty {
                            GlassPillButton(
                                title: "粘贴",
                                systemName: "doc.on.clipboard",
                                height: 24,
                                helpText: "粘贴剪贴板并翻译（Command-Shift-V）"
                            ) {
                                store.pasteFromClipboard(autoTranslate: autoTranslate)
                            }
                        } else {
                            if store.sourceText.hasCollapsibleLineBreaks {
                                GlassPillButton(
                                    title: "合并换行",
                                    systemName: "text.justify.left",
                                    height: 24,
                                    helpText: "合并 PDF 或文档中的多余断行（Command-Shift-M）"
                                ) {
                                    store.mergeSourceLineBreaks(autoTranslate: autoTranslate)
                                }
                            }

                            let isSpeakingSource = store.speakingTarget == .source
                            GlassCircleButton(
                                systemName: isSpeakingSource ? "stop.fill" : "speaker.wave.2",
                                size: 24,
                                iconSize: 10.5,
                                isActive: isSpeakingSource,
                                activeColor: theme.brandAccent,
                                helpText: isSpeakingSource ? "停止朗读" : "朗读原文",
                                accessibilityText: isSpeakingSource ? "停止朗读原文" : "朗读原文"
                            ) {
                                store.speakSource()
                            }

                            let isSourceCopied = store.copiedItem == .source
                            GlassCircleButton(
                                systemName: isSourceCopied ? "checkmark" : "doc.on.doc",
                                size: 24,
                                iconSize: 10.5,
                                isActive: isSourceCopied,
                                activeColor: theme.confirmedGreen,
                                helpText: isSourceCopied ? "已复制原文" : "复制原文",
                                accessibilityText: isSourceCopied ? "已复制原文" : "复制原文"
                            ) {
                                store.copySource()
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)

            // Source Text Editor
            AlignedTextEditor(
                text: $store.sourceText,
                placeholder: store.sourcePlaceholder,
                textRevision: store.sourceTextRevision,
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
            .padding(.horizontal, 4)

            if showPhonetics, let phonetic = store.sourcePhonetic {
                phoneticInsetTray(
                    phonetic,
                    copyItem: .sourcePhonetic,
                    isSpeakingInline: store.speakingTarget == .source,
                    speakLabel: "朗读原文",
                    copyLabel: "复制原文音标",
                    onSpeakInline: { store.speakSource() }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: DuoyiTheme.platterRadius, style: .continuous)
                .fill(theme.sourcePlatterFill)
        )
        .clipShape(RoundedRectangle(cornerRadius: DuoyiTheme.platterRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DuoyiTheme.platterRadius, style: .continuous)
                .strokeBorder(theme.platterSpecularRim, lineWidth: 1)
        }
        .shadow(color: theme.platterShadow, radius: 10, x: 0, y: 3)
    }

    // MARK: - Translation Column (Right)

    @ViewBuilder
    private var translationColumn: some View {
        if selectedEngine == .both {
            dualEngineColumn
        } else {
            singleTranslationPlatter
        }
    }

    private var singleTranslationPlatter: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Floating Platter Header (38pt)
            HStack(spacing: 6) {
                Text(store.targetLabel)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Text("译文")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(theme.brandAccent)
                    .padding(.horizontal, 7)
                    .frame(height: 19)
                    .background(
                        Capsule(style: .continuous)
                            .fill(theme.accentSoftFill)
                    )

                Spacer(minLength: 4)

                if !store.translatedText.isEmpty {
                    GlassEffectContainer(spacing: 5) {
                        HStack(spacing: 5) {
                            let isSpeakingTarget = store.speakingTarget == .primaryTranslation
                            GlassCircleButton(
                                systemName: isSpeakingTarget ? "stop.fill" : "speaker.wave.2",
                                size: 24,
                                iconSize: 10.5,
                                isActive: isSpeakingTarget,
                                activeColor: theme.brandAccent,
                                helpText: isSpeakingTarget ? "停止朗读" : "朗读译文",
                                accessibilityText: isSpeakingTarget ? "停止朗读译文" : "朗读译文"
                            ) {
                                store.speakTranslation()
                            }

                            let isCopied = store.copiedItem == .translation
                            GlassPillButton(
                                title: isCopied ? "已复制" : "复制",
                                systemName: isCopied ? "checkmark" : "doc.on.doc",
                                height: 24,
                                isConfirmed: isCopied,
                                helpText: "复制全文译文（Command-Shift-C）",
                                accessibilityText: isCopied ? "已复制译文" : "复制译文"
                            ) {
                                store.copyTranslation()
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)

            // Translation Text View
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
            .opacity(store.isPrimaryStale ? 0.50 : 1.0)
            .animation(.easeInOut(duration: 0.16), value: store.isPrimaryStale)
            .accessibilityLabel("\(store.targetLabel)译文")

            if showAlternatives,
               !store.alternativeTranslations.isEmpty || !store.dictionarySenses.isEmpty {
                alternativesInsetTray
                    .opacity(store.isPrimaryStale ? 0.50 : 1.0)
                    .animation(.easeInOut(duration: 0.16), value: store.isPrimaryStale)
            }

            if showPhonetics, let phonetic = store.targetPhonetic {
                phoneticInsetTray(
                    phonetic,
                    copyItem: .targetPhonetic,
                    isSpeakingInline: store.speakingTarget == .primaryTranslation,
                    speakLabel: "朗读译文",
                    copyLabel: "复制译文音标",
                    onSpeakInline: { store.speakTranslation() }
                )
                .opacity(store.isTranslationStale ? 0.50 : 1.0)
                .animation(.easeInOut(duration: 0.16), value: store.isTranslationStale)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: DuoyiTheme.platterRadius, style: .continuous)
                    .fill(theme.targetPlatterBaseDark)
                RoundedRectangle(cornerRadius: DuoyiTheme.platterRadius, style: .continuous)
                    .fill(theme.targetPlatterFill)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: DuoyiTheme.platterRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DuoyiTheme.platterRadius, style: .continuous)
                .strokeBorder(theme.platterSpecularRim, lineWidth: 1)
        }
        .shadow(color: theme.platterShadow, radius: 10, x: 0, y: 3)
    }

    // MARK: - Dual Engine Spatial Column (No Nested 3-Layer Boxes)

    private var dualEngineColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            dualTranslationPlatter(
                title: "Google 翻译",
                subtitle: store.targetLabel,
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

            dualTranslationPlatter(
                title: "本地翻译",
                subtitle: store.targetLabel,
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

            if showAlternatives,
               !store.alternativeTranslations.isEmpty || !store.dictionarySenses.isEmpty {
                alternativesInsetTray(outerPadding: false)
                    .opacity(store.isPrimaryStale ? 0.50 : 1.0)
                    .animation(.easeInOut(duration: 0.16), value: store.isPrimaryStale)
            }

            if showPhonetics, let phonetic = store.targetPhonetic {
                phoneticInsetTray(
                    phonetic,
                    copyItem: .targetPhonetic,
                    outerPadding: false,
                    isSpeakingInline: store.speakingTarget == .primaryTranslation,
                    speakLabel: "朗读译文",
                    copyLabel: "复制译文音标",
                    onSpeakInline: { store.speakTranslation() }
                )
                .opacity(store.isTranslationStale ? 0.50 : 1.0)
                .animation(.easeInOut(duration: 0.16), value: store.isTranslationStale)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func dualTranslationPlatter(
        title: String,
        subtitle: String,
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
                HStack(spacing: 5) {
                    Image(systemName: symbolName)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(badgeTint)
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.system(size: 10.5, weight: .medium))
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
                    GlassEffectContainer(spacing: 4) {
                        HStack(spacing: 4) {
                            GlassCircleButton(
                                systemName: isSpeaking ? "stop.fill" : "speaker.wave.1",
                                size: 22,
                                iconSize: 10,
                                isActive: isSpeaking,
                                activeColor: theme.brandAccent,
                                helpText: isSpeaking ? "停止朗读" : "朗读\(title)",
                                accessibilityText: isSpeaking ? "停止朗读\(title)" : "朗读\(title)",
                                action: onSpeak
                            )

                            GlassPillButton(
                                title: isCopied ? "已复制" : "复制",
                                systemName: isCopied ? "checkmark" : "doc.on.doc",
                                height: 22,
                                isConfirmed: isCopied,
                                helpText: "复制\(title)结果",
                                accessibilityText: isCopied ? "已复制\(title)" : "复制\(title)",
                                action: onCopy
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)

            SelectableTextView(
                text: text,
                placeholder: placeholder,
                font: .systemFont(ofSize: 14.5),
                lineSpacing: 4.5,
                textInset: NSSize(width: 8, height: 4),
                highlightedRanges: highlightedRanges,
                onCopyAll: onCopy,
                onEscape: escapeDismissHandler
            )
            .padding(.horizontal, 2)
            .padding(.bottom, 6)
            .opacity(isStale ? 0.50 : 1.0)
            .animation(.easeInOut(duration: 0.16), value: isStale)
            .accessibilityLabel("\(title)结果")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: DuoyiTheme.subPlatterRadius, style: .continuous)
                    .fill(theme.targetPlatterBaseDark)
                RoundedRectangle(cornerRadius: DuoyiTheme.subPlatterRadius, style: .continuous)
                    .fill(theme.targetPlatterFill)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: DuoyiTheme.subPlatterRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DuoyiTheme.subPlatterRadius, style: .continuous)
                .strokeBorder(theme.platterSpecularRim, lineWidth: 1)
        }
        .shadow(color: theme.platterShadow, radius: 8, x: 0, y: 2)
    }

    // MARK: - Concentric Inset Trays (Alternatives & Phonetics)

    private var alternativesInsetTray: some View {
        alternativesInsetTray(outerPadding: true)
    }

    private func alternativesInsetTray(outerPadding: Bool) -> some View {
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
                                .padding(.top, 1.5)

                            GlassCircleButton(
                                systemName: isCopied ? "checkmark" : "doc.on.doc",
                                size: 22,
                                iconSize: 10,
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
                                .padding(.top, 1.5)

                            GlassCircleButton(
                                systemName: isCopied ? "checkmark" : "doc.on.doc",
                                size: 22,
                                iconSize: 10,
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
            .frame(maxHeight: 92)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: DuoyiTheme.trayRadius, style: .continuous)
                .fill(theme.insetTrayFill)
        )
        .overlay {
            RoundedRectangle(cornerRadius: DuoyiTheme.trayRadius, style: .continuous)
                .strokeBorder(theme.insetTrayBorder, lineWidth: 0.75)
        }
        .padding(.horizontal, outerPadding ? 8 : 0)
        .padding(.bottom, outerPadding ? 8 : 0)
    }

    @ViewBuilder
    private func phoneticInsetTray(
        _ content: PhoneticContent,
        copyItem: CopiedItem,
        outerPadding: Bool = true,
        isSpeakingInline: Bool,
        speakLabel: String,
        copyLabel: String,
        onSpeakInline: @escaping () -> Void
    ) -> some View {
        Group {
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
        .background(
            RoundedRectangle(cornerRadius: DuoyiTheme.trayRadius, style: .continuous)
                .fill(theme.insetTrayFill)
        )
        .overlay {
            RoundedRectangle(cornerRadius: DuoyiTheme.trayRadius, style: .continuous)
                .strokeBorder(theme.insetTrayBorder, lineWidth: 0.75)
        }
        .padding(.horizontal, outerPadding ? 8 : 0)
        .padding(.bottom, outerPadding ? 8 : 0)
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
        HStack(spacing: 8) {
            GlassCircleButton(
                systemName: isSpeaking ? "stop.fill" : "speaker.wave.1",
                size: 22,
                iconSize: 10,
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

            GlassCircleButton(
                systemName: isCopied ? "checkmark" : "doc.on.doc",
                size: 22,
                iconSize: 10,
                isActive: isCopied,
                activeColor: theme.confirmedGreen,
                helpText: isCopied ? "已复制音标" : copyLabel,
                accessibilityText: isCopied ? "已复制音标" : copyLabel,
                action: onCopy
            )
        }
        .padding(.horizontal, 8)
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
                GlassPillButton(
                    title: isAllCopied ? "已复制" : "复制全部",
                    systemName: isAllCopied ? "checkmark" : "doc.on.doc",
                    height: 22,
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
            .frame(maxHeight: 88)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    // MARK: - Bottom Floating Liquid Glass Status & Action Bar (48pt)

    private var footer: some View {
        let currentFooterStatus = store.footerStatus
        let color = statusColor(for: currentFooterStatus)
        let isNearLimit = store.characterCount >= 4_500

        return HStack(spacing: 10) {
            // Left: Clear Liquid Glass Status Capsule
            HStack(spacing: 6) {
                Image(systemName: currentFooterStatus.symbolName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(color)
                    .symbolEffect(.pulse, options: .repeating, isActive: store.isWorking)
                    .accessibilityHidden(true)

                Text(currentFooterStatus.message)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(statusTextColor(for: currentFooterStatus))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)

                Text("·")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.quaternary)

                Text("\(store.characterCount) / \(store.characterLimit)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(isNearLimit ? theme.warningAmber : .secondary)
                    .fixedSize()
            }
            .padding(.horizontal, 11)
            .frame(height: 28)
            .glassEffect(.clear, in: .capsule)

            Spacer(minLength: 8)

            // Right: Liquid Glass Secondary Circles + Prominent Liquid Glass CTA
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    ShareLink(item: store.primaryDisplayTranslation) {
                        GlassShareCircleLabel(isDisabled: !store.hasAnyTranslation)
                    }
                    .buttonStyle(.plain)
                    .disabled(!store.hasAnyTranslation)
                    .help("分享译文")
                    .accessibilityLabel("分享译文")

                    GlassCircleButton(
                        systemName: "trash",
                        size: 28,
                        iconSize: 12,
                        helpText: "清空",
                        accessibilityText: "清空",
                        isDisabled: !store.hasInput && !store.hasAnyTranslation
                    ) {
                        store.clear()
                    }

                    translatePrimaryButton
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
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
                    .opacity(0.84)
            }
            .padding(.horizontal, 6)
            .frame(height: 22)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .tint(theme.brandAccent)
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
            theme.warningAmber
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

            GlassCircleButton(
                systemName: isCopied ? "checkmark" : "doc.on.doc",
                size: 22,
                iconSize: 10,
                isActive: isCopied,
                activeColor: theme.confirmedGreen,
                helpText: isCopied ? "已复制" : "复制单词与音标",
                action: onCopy
            )
        }
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered ? theme.rowHoverFill : .clear)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}
