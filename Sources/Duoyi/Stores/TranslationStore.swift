import AppKit
import Foundation
import Observation
import Translation

@MainActor
@Observable
final class TranslationStore {
    let characterLimit = 5_000
    private let historyStorageKey = "recentTranslationHistory"
    private let maxHistoryCount = 15
    private let maxHistoryEntryLength = 1_500

    var sourceText = ""
    var isPinned = false
    var pendingPinnedWindowFrame: NSRect?

    private(set) var translatedText = ""
    private(set) var secondaryTranslatedText = ""
    private(set) var secondaryStatus: TranslationStatus = .idle
    private(set) var alternativeTranslations: [String] = []
    private(set) var dictionarySenses: [DictionarySense] = []
    private(set) var sourcePhonetic: PhoneticContent?
    private(set) var targetPhonetic: PhoneticContent?
    private(set) var copiedItem: CopiedItem?
    private(set) var speakingTarget: SpeakingTarget?
    private(set) var mode: TranslationMode = .automatic
    private(set) var status: TranslationStatus = .idle
    private(set) var translationConfiguration: TranslationSession.Configuration?
    private(set) var isPrimaryStale = false
    private(set) var isSecondaryStale = false
    private(set) var focusTrigger = 0
    private(set) var sourceTextRevision = 0
    private(set) var recentHistory: [TranslationHistoryItem] = []

    private var lastTranslatedDirection: TranslationDirection?
    private var configurationDirection: TranslationDirection?
    private var pendingOnlineRequest: TranslationRequest?
    private var pendingLocalRequest: TranslationRequest?
    private var debounceTask: Task<Void, Never>?
    private var sourcePhoneticDebounceTask: Task<Void, Never>?
    private var availabilityTask: Task<Void, Never>?
    private var onlineTranslationTask: Task<Void, Never>?
    private var sourcePhoneticTask: Task<Void, Never>?
    private var targetPhoneticTask: Task<Void, Never>?
    private var copiedResetTask: Task<Void, Never>?
    private var suppressNextSourceChange = false
    private let speechService = SpeechService()

    init() {
        recentHistory = loadHistory()
        speechService.onFinish = { [weak self] in
            self?.speakingTarget = nil
        }
        Task.detached(priority: .utility) {
            await PhoneticService.shared.prewarm()
        }
    }

    var speechAccent: SpeechAccent {
        guard let raw = UserDefaults.standard.string(forKey: SpeechAccent.storageKey),
              let accent = SpeechAccent(rawValue: raw) else {
            return .us
        }
        return accent
    }

    var speechVoiceSource: SpeechVoiceSource {
        guard let raw = UserDefaults.standard.string(forKey: SpeechVoiceSource.storageKey),
              let source = SpeechVoiceSource(rawValue: raw) else {
            return .onlineFirst
        }
        return source
    }

    var currentEngine: TranslationEngine {
        guard let raw = UserDefaults.standard.string(forKey: TranslationEngine.storageKey),
              let engine = TranslationEngine(rawValue: raw) else {
            return .local
        }
        return engine
    }

    var googleAPIKey: String {
        UserDefaults.standard.string(forKey: TranslationEngine.googleAPIKeyStorageKey) ?? ""
    }

    var showPhonetics: Bool {
        if UserDefaults.standard.object(forKey: TranslationEngine.showPhoneticsStorageKey) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: TranslationEngine.showPhoneticsStorageKey)
    }

    var showAlternatives: Bool {
        if UserDefaults.standard.object(forKey: TranslationEngine.showAlternativesStorageKey) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: TranslationEngine.showAlternativesStorageKey)
    }

    var activeDirection: TranslationDirection {
        switch mode {
        case .automatic:
            TranslationDirection.detect(for: sourceText)
        case .fixed(let direction):
            direction
        }
    }

    var isUsingAutomaticDetection: Bool {
        if case .automatic = mode {
            return true
        }
        return false
    }

    var sourceLabel: String { activeDirection.sourceTitle }
    var targetLabel: String { activeDirection.targetTitle }
    var sourcePlaceholder: String { activeDirection.sourcePlaceholder }
    var targetPlaceholder: String { activeDirection.targetPlaceholder }
    var characterCount: Int { sourceText.count }
    var hasInput: Bool {
        !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var primaryDisplayTranslation: String {
        !translatedText.isEmpty ? translatedText : secondaryTranslatedText
    }
    var hasAnyTranslation: Bool {
        !translatedText.isEmpty || !secondaryTranslatedText.isEmpty
    }

    var isTranslationStale: Bool {
        if currentEngine == .both {
            return isPrimaryStale || isSecondaryStale
        }
        return isPrimaryStale
    }

    var isWorking: Bool {
        if statusIsWorking(status) {
            return true
        }
        return currentEngine == .both && statusIsWorking(secondaryStatus)
    }

    var footerStatus: TranslationStatus {
        if status == .copied || status == .phoneticCopied {
            return status
        }
        guard currentEngine == .both else {
            return status
        }

        let primaryWorking = statusIsWorking(status)
        let secondaryWorking = statusIsWorking(secondaryStatus)
        if primaryWorking && secondaryWorking {
            return .translatingDual
        }
        if primaryWorking {
            return status
        }
        if secondaryWorking {
            return secondaryStatus
        }

        switch (status, secondaryStatus) {
        case (.completed, .completed):
            return .completed
        case (.completed, .failed):
            return .partialCompleted("已完成（本地引擎不可用）")
        case (.failed, .completed):
            return .partialCompleted("已完成（Google 暂不可用）")
        default:
            return status
        }
    }

    func consumePendingPinnedWindowFrame() -> NSRect? {
        defer { pendingPinnedWindowFrame = nil }
        return pendingPinnedWindowFrame
    }

    func requestInputFocus() {
        focusTrigger &+= 1
    }

    func handleSourceChanged(autoTranslate: Bool) {
        if sourceText.count > characterLimit {
            setSourceTextProgrammatically(String(sourceText.prefix(characterLimit)))
            return
        }

        if suppressNextSourceChange {
            suppressNextSourceChange = false
            return
        }

        guard hasInput else {
            cancelPendingWork()
            clearOutputs()
            isPrimaryStale = false
            isSecondaryStale = false
            lastTranslatedDirection = nil
            status = .idle
            return
        }

        debounceTask?.cancel()
        availabilityTask?.cancel()
        onlineTranslationTask?.cancel()
        pendingOnlineRequest = nil
        pendingLocalRequest = nil

        let currentDirection = activeDirection
        if let lastDir = lastTranslatedDirection, lastDir != currentDirection {
            clearOutputs(keepingSourcePhonetic: false)
            isPrimaryStale = false
            isSecondaryStale = false
        } else {
            isPrimaryStale = !translatedText.isEmpty
            isSecondaryStale = !secondaryTranslatedText.isEmpty
        }

        if showPhonetics {
            scheduleSourcePhoneticRefresh(for: sourceText)
        } else {
            cancelSourcePhoneticTasks()
            sourcePhonetic = nil
        }

        if autoTranslate {
            status = .pendingTranslation
            if currentEngine == .both {
                secondaryStatus = .pendingTranslation
            }
            scheduleTranslation()
        } else {
            status = .readyToTranslate
            if currentEngine == .both {
                secondaryStatus = .readyToTranslate
            }
        }
    }

    func handleAutoTranslateChanged(isEnabled: Bool) {
        guard hasInput else { return }
        if isEnabled {
            status = .pendingTranslation
            scheduleTranslation()
        } else {
            debounceTask?.cancel()
            if !isWorking && !hasAnyTranslation {
                status = .readyToTranslate
            }
        }
    }

    func handleEngineChanged(autoTranslate: Bool) {
        cancelPendingWork()
        clearOutputs(keepingSourcePhonetic: true)
        isPrimaryStale = false
        isSecondaryStale = false

        guard hasInput else {
            sourcePhonetic = nil
            status = .idle
            return
        }

        if autoTranslate || !isWorking {
            beginTranslation()
        }
    }

    func handleShowPhoneticsChanged(_ isEnabled: Bool) {
        guard isEnabled else {
            cancelPhoneticTasks()
            sourcePhonetic = nil
            targetPhonetic = nil
            return
        }

        if hasInput {
            refreshSourcePhonetic(for: sourceText)
        }
        let targetText = primaryDisplayTranslation
        if !targetText.isEmpty {
            refreshTargetPhonetic(for: targetText)
        }
    }

    func handleShowAlternativesChanged(_ isEnabled: Bool) {
        guard isEnabled else {
            alternativeTranslations = []
            dictionarySenses = []
            return
        }

        if hasInput, currentEngine.usesGoogle {
            beginTranslation()
        }
    }

    func submitTranslation() {
        debounceTask?.cancel()
        beginTranslation()
    }

    func chooseDirection(_ direction: TranslationDirection, autoTranslate: Bool) {
        mode = .fixed(direction)
        clearOutputs(keepingSourcePhonetic: true)
        isPrimaryStale = false
        isSecondaryStale = false
        guard hasInput else { return }

        if showPhonetics {
            refreshSourcePhonetic(for: sourceText)
        }

        if autoTranslate {
            status = .pendingTranslation
            scheduleTranslation()
        } else {
            status = .readyToTranslate
        }
    }

    func useAutomaticDirection(autoTranslate: Bool) {
        mode = .automatic
        clearOutputs(keepingSourcePhonetic: true)
        isPrimaryStale = false
        isSecondaryStale = false
        guard hasInput else { return }

        if showPhonetics {
            refreshSourcePhonetic(for: sourceText)
        }

        if autoTranslate {
            status = .pendingTranslation
            scheduleTranslation()
        } else {
            status = .readyToTranslate
        }
    }

    func swapLanguages(autoTranslate: Bool = true) {
        stopSpeaking()
        debounceTask?.cancel()
        sourcePhoneticDebounceTask?.cancel()
        availabilityTask?.cancel()
        onlineTranslationTask?.cancel()
        cancelPhoneticTasks()
        pendingOnlineRequest = nil
        pendingLocalRequest = nil
        invalidateTranslationConfiguration()

        let currentDirection = activeDirection
        let swappedDirection = currentDirection.swapped
        let previousSource = sourceText
        let previousTranslation = primaryDisplayTranslation
        let previousSourcePhonetic = sourcePhonetic
        let previousTargetPhonetic = targetPhonetic

        mode = .fixed(swappedDirection)

        // Never wipe user input if no translation exists yet; simply flip direction and translate.
        if previousTranslation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            clearOutputs(keepingSourcePhonetic: true)
            isPrimaryStale = false
            isSecondaryStale = false
            if hasInput {
                if showPhonetics {
                    refreshSourcePhonetic(for: sourceText)
                }
                if autoTranslate {
                    beginTranslation()
                } else {
                    status = .readyToTranslate
                }
            } else {
                status = .idle
            }
            requestInputFocus()
            return
        }

        suppressNextSourceChange = true
        setSourceTextProgrammatically(previousTranslation)
        translatedText = previousSource
        if currentEngine == .both {
            secondaryTranslatedText = previousSource
            secondaryStatus = .completed
        } else {
            secondaryTranslatedText = ""
            secondaryStatus = .idle
        }
        alternativeTranslations = []
        dictionarySenses = []
        sourcePhonetic = previousTargetPhonetic
        targetPhonetic = previousSourcePhonetic
        lastTranslatedDirection = swappedDirection
        isPrimaryStale = false
        isSecondaryStale = false
        status = .completed
        requestInputFocus()
    }

    func clear() {
        stopSpeaking()
        suppressNextSourceChange = true
        setSourceTextProgrammatically("")
        clearOutputs()
        isPrimaryStale = false
        isSecondaryStale = false
        lastTranslatedDirection = nil
        copiedItem = nil
        copiedResetTask?.cancel()
        cancelPendingWork()
        status = .idle
        requestInputFocus()
    }

    func copySource() {
        guard !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        copyText(sourceText, item: .source, status: .copied)
    }

    func pasteFromClipboard(autoTranslate: Bool) {
        guard let clipboardText = NSPasteboard.general.string(forType: .string) else { return }
        let limited = String(clipboardText.prefix(characterLimit))
        guard !limited.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        if sourceText == limited {
            beginTranslation()
        } else {
            setSourceTextProgrammatically(limited)
            if !autoTranslate {
                beginTranslation()
            }
        }
        requestInputFocus()
    }

    func mergeSourceLineBreaks(autoTranslate: Bool) {
        let merged = sourceText.collapsingHardLineBreaks()
        guard !merged.isEmpty, merged != sourceText else { return }
        setSourceTextProgrammatically(merged)
        if !autoTranslate {
            beginTranslation()
        }
        requestInputFocus()
    }

    func copyTranslation() {
        let content = primaryDisplayTranslation
        guard !content.isEmpty else { return }
        copyText(content, item: .translation, status: .copied)
    }

    func copySecondaryTranslation() {
        guard !secondaryTranslatedText.isEmpty else { return }
        copyText(secondaryTranslatedText, item: .secondaryTranslation, status: .copied)
    }

    func copyPhonetic(_ text: String, item: CopiedItem) {
        copyText(text, item: item, status: .phoneticCopied)
    }

    func copyText(_ text: String, item: CopiedItem, status newStatus: TranslationStatus = .copied) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        writeToPasteboard(trimmed)
        status = newStatus
        markCopied(item)
    }

    func stopSpeaking() {
        speechService.stop()
        speakingTarget = nil
    }

    func speakSource() {
        toggleSpeak(
            sourceText,
            isChinese: activeDirection == .chineseToEnglish,
            target: .source
        )
    }

    func speakTranslation() {
        toggleSpeak(
            primaryDisplayTranslation,
            isChinese: activeDirection == .englishToChinese,
            target: .primaryTranslation
        )
    }

    func speakSecondaryTranslation() {
        toggleSpeak(
            secondaryTranslatedText,
            isChinese: activeDirection == .englishToChinese,
            target: .secondaryTranslation
        )
    }

    func speakWord(_ word: String) {
        toggleSpeak(word, isChinese: false, target: .word(word))
    }

    func restoreHistoryItem(_ item: TranslationHistoryItem) {
        stopSpeaking()
        cancelPendingWork()

        suppressNextSourceChange = true
        setSourceTextProgrammatically(item.sourceText)
        translatedText = item.translatedText
        secondaryTranslatedText = item.secondaryTranslatedText
        alternativeTranslations = []
        dictionarySenses = []
        mode = .fixed(item.direction)
        lastTranslatedDirection = item.direction
        isPrimaryStale = false
        isSecondaryStale = false
        status = .completed
        secondaryStatus = item.secondaryTranslatedText.isEmpty ? .idle : .completed

        if showPhonetics {
            refreshSourcePhonetic(for: item.sourceText)
            let target = primaryDisplayTranslation
            if !target.isEmpty {
                refreshTargetPhonetic(for: target)
            } else {
                targetPhonetic = nil
            }
        } else {
            sourcePhonetic = nil
            targetPhonetic = nil
        }

        requestInputFocus()
    }

    func clearHistory() {
        recentHistory = []
        UserDefaults.standard.removeObject(forKey: historyStorageKey)
    }

    var activeRequestID: UUID? { pendingLocalRequest?.id }
    var activeRequestText: String? { pendingLocalRequest?.text }

    func markTranslationInProgress(requestID: UUID) {
        guard let request = pendingLocalRequest, request.id == requestID else { return }
        setLocalStatus(.translating, isSecondary: request.isSecondary)
    }

    func finishTranslation(_ text: String, requestID: UUID) {
        guard let request = pendingLocalRequest, request.id == requestID else { return }
        pendingLocalRequest = nil
        lastTranslatedDirection = request.direction

        if request.isSecondary {
            secondaryTranslatedText = text
            secondaryStatus = .completed
            isSecondaryStale = false
            if translatedText.isEmpty, showPhonetics {
                refreshTargetPhonetic(for: text)
            }
            recordHistoryIfNeeded(
                source: request.text,
                primary: translatedText,
                secondary: text,
                direction: request.direction
            )
        } else {
            translatedText = text
            status = .completed
            isPrimaryStale = false
            if showPhonetics {
                refreshTargetPhonetic(for: text)
            }
            recordHistoryIfNeeded(
                source: request.text,
                primary: text,
                secondary: secondaryTranslatedText,
                direction: request.direction
            )
        }
    }

    func finishTranslationFailure(_ message: String, requestID: UUID) {
        guard let request = pendingLocalRequest, request.id == requestID else { return }
        pendingLocalRequest = nil

        if request.isSecondary {
            if isSecondaryStale {
                secondaryTranslatedText = ""
                isSecondaryStale = false
            }
        } else {
            if isPrimaryStale {
                translatedText = ""
                targetPhonetic = nil
                isPrimaryStale = false
            }
        }
        setLocalStatus(.failed(message), isSecondary: request.isSecondary)
    }

    // MARK: - Private helpers

    private func setSourceTextProgrammatically(_ newValue: String) {
        sourceText = newValue
        sourceTextRevision &+= 1
    }

    private func toggleSpeak(_ text: String, isChinese: Bool, target: SpeakingTarget) {
        if speakingTarget == target {
            stopSpeaking()
            return
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        speakingTarget = target
        speechService.speak(
            text,
            isChinese: isChinese,
            accent: speechAccent,
            voiceSource: speechVoiceSource
        )
    }

    private func statusIsWorking(_ status: TranslationStatus) -> Bool {
        switch status {
        case .checkingAvailability, .awaitingLanguageDownload, .translating, .translatingOnline, .translatingDual:
            true
        default:
            false
        }
    }

    private func setLocalStatus(_ newStatus: TranslationStatus, isSecondary: Bool) {
        if isSecondary {
            secondaryStatus = newStatus
        } else {
            status = newStatus
        }
    }

    private func clearOutputs(keepingSourcePhonetic: Bool = false) {
        translatedText = ""
        secondaryTranslatedText = ""
        secondaryStatus = .idle
        alternativeTranslations = []
        dictionarySenses = []
        targetPhonetic = nil
        if !keepingSourcePhonetic {
            sourcePhonetic = nil
        }
    }

    private func scheduleSourcePhoneticRefresh(for text: String) {
        sourcePhoneticDebounceTask?.cancel()
        sourcePhoneticDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled, let self, self.sourceText == text else { return }
            self.refreshSourcePhonetic(for: text)
        }
    }

    private func scheduleTranslation() {
        debounceTask?.cancel()
        let delayNanoseconds: UInt64 = currentEngine.usesGoogle ? 650_000_000 : 350_000_000
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            guard !Task.isCancelled else { return }
            self?.beginTranslation()
        }
    }

    private func beginTranslation() {
        guard hasInput else {
            status = .failed("请输入需要翻译的内容")
            return
        }

        availabilityTask?.cancel()
        onlineTranslationTask?.cancel()
        pendingOnlineRequest = nil
        pendingLocalRequest = nil

        let direction = activeDirection
        if let lastDir = lastTranslatedDirection, lastDir != direction {
            clearOutputs(keepingSourcePhonetic: true)
            isPrimaryStale = false
            isSecondaryStale = false
        } else {
            isPrimaryStale = !translatedText.isEmpty
            isSecondaryStale = !secondaryTranslatedText.isEmpty
        }

        if showPhonetics {
            refreshSourcePhonetic(for: sourceText)
        } else {
            sourcePhonetic = nil
            targetPhonetic = nil
        }

        switch currentEngine {
        case .local:
            secondaryTranslatedText = ""
            secondaryStatus = .idle
            isSecondaryStale = false
            alternativeTranslations = []
            dictionarySenses = []
            let localRequest = TranslationRequest(
                id: UUID(),
                text: sourceText,
                direction: direction,
                isSecondary: false
            )
            pendingLocalRequest = localRequest
            startLocalAppleTranslation(for: localRequest)

        case .google:
            invalidateTranslationConfiguration()
            secondaryTranslatedText = ""
            secondaryStatus = .idle
            isSecondaryStale = false
            let onlineRequest = TranslationRequest(
                id: UUID(),
                text: sourceText,
                direction: direction,
                isSecondary: false
            )
            pendingOnlineRequest = onlineRequest
            startOnlineGoogleTranslation(for: onlineRequest)

        case .both:
            let onlineRequest = TranslationRequest(
                id: UUID(),
                text: sourceText,
                direction: direction,
                isSecondary: false
            )
            let localRequest = TranslationRequest(
                id: UUID(),
                text: sourceText,
                direction: direction,
                isSecondary: true
            )
            pendingOnlineRequest = onlineRequest
            pendingLocalRequest = localRequest
            startOnlineGoogleTranslation(for: onlineRequest)
            startLocalAppleTranslation(for: localRequest)
        }
    }

    private func startOnlineGoogleTranslation(for request: TranslationRequest) {
        status = .translatingOnline
        let apiKey = googleAPIKey

        onlineTranslationTask = Task { [weak self] in
            do {
                let result = try await GoogleTranslateService.translate(
                    text: request.text,
                    direction: request.direction,
                    apiKey: apiKey
                )
                guard !Task.isCancelled, let self, self.pendingOnlineRequest?.id == request.id else {
                    return
                }

                self.pendingOnlineRequest = nil
                self.translatedText = result.translatedText
                self.alternativeTranslations = self.showAlternatives ? result.alternatives : []
                self.dictionarySenses = self.showAlternatives ? result.dictionarySenses : []
                self.lastTranslatedDirection = request.direction
                self.isPrimaryStale = false
                self.status = .completed

                self.recordHistoryIfNeeded(
                    source: request.text,
                    primary: result.translatedText,
                    secondary: self.secondaryTranslatedText,
                    direction: request.direction
                )

                if self.showPhonetics {
                    if let srcHint = result.sourceTransliteration,
                       request.text.isPredominantlyChinese || request.text.count <= 100 {
                        self.refreshSourcePhonetic(for: request.text, googleHint: srcHint)
                    } else if self.sourcePhonetic == nil {
                        self.refreshSourcePhonetic(for: request.text, googleHint: result.sourceTransliteration)
                    }
                    self.refreshTargetPhonetic(
                        for: result.translatedText,
                        googleHint: result.targetTransliteration
                    )
                }
            } catch is CancellationError {
                return
            } catch {
                guard let self, self.pendingOnlineRequest?.id == request.id else { return }
                self.pendingOnlineRequest = nil
                if self.isPrimaryStale {
                    self.translatedText = ""
                    self.alternativeTranslations = []
                    self.dictionarySenses = []
                    self.targetPhonetic = nil
                    self.isPrimaryStale = false
                }
                let message = error.localizedDescription.isEmpty
                    ? "Google 翻译暂时不可用，请重试"
                    : error.localizedDescription
                self.status = .failed(message)

                if self.showPhonetics,
                   self.targetPhonetic == nil,
                   !self.secondaryTranslatedText.isEmpty {
                    self.refreshTargetPhonetic(for: self.secondaryTranslatedText)
                }
            }
        }
    }

    private func startLocalAppleTranslation(for request: TranslationRequest) {
        setLocalStatus(.checkingAvailability, isSecondary: request.isSecondary)

        availabilityTask = Task { [weak self] in
            let availability = LanguageAvailability()
            let availabilityStatus = await availability.status(
                from: request.direction.sourceLanguage,
                to: request.direction.targetLanguage
            )
            guard !Task.isCancelled, let self, self.pendingLocalRequest?.id == request.id else {
                return
            }

            switch availabilityStatus {
            case .unsupported:
                self.finishTranslationFailure("系统暂不支持这个中英文方向", requestID: request.id)
            case .installed:
                self.activateTranslation(for: request)
            case .supported:
                self.setLocalStatus(.awaitingLanguageDownload, isSecondary: request.isSecondary)
                self.activateTranslation(for: request)
            @unknown default:
                self.finishTranslationFailure("系统返回了未知的语言包状态", requestID: request.id)
            }
        }
    }

    private func activateTranslation(for request: TranslationRequest) {
        guard pendingLocalRequest?.id == request.id else { return }

        if configurationDirection == request.direction, var configuration = translationConfiguration {
            configuration.invalidate()
            translationConfiguration = configuration
        } else {
            translationConfiguration = TranslationSession.Configuration(
                source: request.direction.sourceLanguage,
                target: request.direction.targetLanguage
            )
            configurationDirection = request.direction
        }
    }

    private func refreshSourcePhonetic(
        for text: String,
        googleHint: String? = nil
    ) {
        sourcePhoneticTask?.cancel()
        let isChinese = text.isPredominantlyChinese
        sourcePhoneticTask = Task { [weak self] in
            let result = await PhoneticService.shared.analyze(
                for: text,
                isChinese: isChinese,
                googleHint: googleHint
            )
            guard !Task.isCancelled, let self, self.showPhonetics, self.sourceText == text else {
                return
            }
            self.sourcePhonetic = result
        }
    }

    private func refreshTargetPhonetic(
        for text: String,
        googleHint: String? = nil
    ) {
        targetPhoneticTask?.cancel()
        let isChinese = text.isPredominantlyChinese
        targetPhoneticTask = Task { [weak self] in
            let result = await PhoneticService.shared.analyze(
                for: text,
                isChinese: isChinese,
                googleHint: googleHint
            )
            guard !Task.isCancelled,
                  let self,
                  self.showPhonetics,
                  (self.translatedText == text || self.secondaryTranslatedText == text) else {
                return
            }
            self.targetPhonetic = result
        }
    }

    private func recordHistoryIfNeeded(
        source: String,
        primary: String,
        secondary: String,
        direction: TranslationDirection
    ) {
        let trimmedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPrimary = primary.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSecondary = secondary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSource.isEmpty,
              (!trimmedPrimary.isEmpty || !trimmedSecondary.isEmpty),
              trimmedSource.count <= maxHistoryEntryLength,
              trimmedPrimary.count <= maxHistoryEntryLength,
              trimmedSecondary.count <= maxHistoryEntryLength else {
            return
        }

        let item = TranslationHistoryItem(
            id: UUID(),
            sourceText: trimmedSource,
            translatedText: trimmedPrimary,
            secondaryTranslatedText: trimmedSecondary,
            direction: direction,
            timestamp: Date()
        )

        var updated = recentHistory.filter {
            !($0.sourceText == trimmedSource && $0.direction == direction)
        }
        updated.insert(item, at: 0)
        if updated.count > maxHistoryCount {
            updated = Array(updated.prefix(maxHistoryCount))
        }
        recentHistory = updated
        saveHistory(updated)
    }

    private func loadHistory() -> [TranslationHistoryItem] {
        guard let data = UserDefaults.standard.data(forKey: historyStorageKey),
              let decoded = try? JSONDecoder().decode([TranslationHistoryItem].self, from: data) else {
            return []
        }
        return Array(decoded.prefix(maxHistoryCount))
    }

    private func saveHistory(_ items: [TranslationHistoryItem]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: historyStorageKey)
    }

    private func writeToPasteboard(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    private func markCopied(_ item: CopiedItem) {
        copiedItem = item
        copiedResetTask?.cancel()
        copiedResetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.copiedItem == item {
                self.copiedItem = nil
            }
        }
    }

    private func cancelSourcePhoneticTasks() {
        sourcePhoneticDebounceTask?.cancel()
        sourcePhoneticTask?.cancel()
    }

    private func cancelPhoneticTasks() {
        sourcePhoneticDebounceTask?.cancel()
        sourcePhoneticTask?.cancel()
        targetPhoneticTask?.cancel()
    }

    private func cancelPendingWork() {
        debounceTask?.cancel()
        availabilityTask?.cancel()
        onlineTranslationTask?.cancel()
        cancelPhoneticTasks()
        pendingOnlineRequest = nil
        pendingLocalRequest = nil
        invalidateTranslationConfiguration()
    }

    private func invalidateTranslationConfiguration() {
        if var configuration = translationConfiguration {
            configuration.invalidate()
            translationConfiguration = configuration
        }
        translationConfiguration = nil
        configurationDirection = nil
    }

    nonisolated static func message(for error: Error) -> String {
        if #available(macOS 26.0, *), TranslationError.notInstalled ~= error {
            return "语言包尚未安装，请允许系统下载后重试"
        }
        if TranslationError.unsupportedLanguagePairing ~= error {
            return "系统暂不支持这个中英文方向"
        }
        if TranslationError.nothingToTranslate ~= error {
            return "请输入需要翻译的内容"
        }

        let cocoaError = error as NSError
        if cocoaError.domain == NSCocoaErrorDomain,
           cocoaError.code == CocoaError.Code.userCancelled.rawValue {
            return "语言包仍在下载中，稍后点击重试即可"
        }
        return error.localizedDescription.isEmpty ? "翻译暂时不可用，请重试" : error.localizedDescription
    }
}

struct TranslationRequest: Sendable {
    let id: UUID
    let text: String
    let direction: TranslationDirection
    let isSecondary: Bool
}
