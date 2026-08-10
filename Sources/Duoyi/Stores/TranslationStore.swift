import AppKit
import AVFoundation
import Foundation
import Observation
import Translation

@MainActor
@Observable
final class TranslationStore {
    let characterLimit = 5_000

    var sourceText = ""
    private(set) var translatedText = ""
    private(set) var mode: TranslationMode = .automatic
    private(set) var status: TranslationStatus = .idle
    private(set) var translationConfiguration: TranslationSession.Configuration?

    private var configurationDirection: TranslationDirection?
    private var pendingRequest: TranslationRequest?
    private var debounceTask: Task<Void, Never>?
    private var availabilityTask: Task<Void, Never>?
    private var suppressNextSourceChange = false
    private let speechSynthesizer = AVSpeechSynthesizer()

    var activeDirection: TranslationDirection {
        switch mode {
        case .automatic:
            sourceText.containsChineseCharacters ? .chineseToEnglish : .englishToChinese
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

    func handleSourceChanged(autoTranslate: Bool) {
        if sourceText.count > characterLimit {
            sourceText = String(sourceText.prefix(characterLimit))
            return
        }

        if suppressNextSourceChange {
            suppressNextSourceChange = false
            return
        }

        guard hasInput else {
            cancelPendingWork()
            translatedText = ""
            status = .idle
            return
        }

        translatedText = ""
        status = .idle
        guard autoTranslate else { return }
        scheduleTranslation()
    }

    func handleAutoTranslateChanged(isEnabled: Bool) {
        guard isEnabled, hasInput else { return }
        scheduleTranslation()
    }

    func submitTranslation() {
        debounceTask?.cancel()
        beginTranslation()
    }

    func chooseDirection(_ direction: TranslationDirection, autoTranslate: Bool) {
        mode = .fixed(direction)
        translatedText = ""
        guard hasInput else { return }

        if autoTranslate {
            scheduleTranslation()
        } else {
            status = .idle
        }
    }

    func useAutomaticDirection(autoTranslate: Bool) {
        mode = .automatic
        translatedText = ""
        guard hasInput else { return }

        if autoTranslate {
            scheduleTranslation()
        } else {
            status = .idle
        }
    }

    func swapLanguages() {
        debounceTask?.cancel()
        availabilityTask?.cancel()

        let currentDirection = activeDirection
        let previousSource = sourceText
        let previousTranslation = translatedText

        mode = .fixed(currentDirection.swapped)
        suppressNextSourceChange = true
        sourceText = previousTranslation
        translatedText = previousSource
        pendingRequest = nil
        invalidateTranslationConfiguration()
        status = previousTranslation.isEmpty ? .idle : .completed
    }

    func clear() {
        suppressNextSourceChange = true
        sourceText = ""
        translatedText = ""
        cancelPendingWork()
        status = .idle
    }

    func copyTranslation() {
        guard !translatedText.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(translatedText, forType: .string)
        status = .copied
    }

    func speakTranslation() {
        guard !translatedText.isEmpty else { return }
        speechSynthesizer.stopSpeaking(at: .immediate)

        let utterance = AVSpeechUtterance(string: translatedText)
        utterance.voice = AVSpeechSynthesisVoice(
            language: activeDirection == .chineseToEnglish ? "en-US" : "zh-CN"
        )
        speechSynthesizer.speak(utterance)
    }

    var activeRequestID: UUID? { pendingRequest?.id }
    var activeRequestText: String? { pendingRequest?.text }

    func markTranslationInProgress(requestID: UUID) {
        guard pendingRequest?.id == requestID else { return }
        status = .translating
    }

    func finishTranslation(_ text: String, requestID: UUID) {
        guard pendingRequest?.id == requestID else { return }
        translatedText = text
        pendingRequest = nil
        status = .completed
    }

    func finishTranslationFailure(_ message: String, requestID: UUID) {
        guard pendingRequest?.id == requestID else { return }
        pendingRequest = nil
        status = .failed(message)
    }

    private func scheduleTranslation() {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self?.beginTranslation()
        }
    }

    private func beginTranslation() {
        guard hasInput else {
            status = .failed("请输入需要翻译的内容")
            return
        }

        let request = TranslationRequest(
            id: UUID(),
            text: sourceText,
            direction: activeDirection
        )
        pendingRequest = request
        status = .checkingAvailability

        availabilityTask?.cancel()
        availabilityTask = Task { [weak self] in
            let availability = LanguageAvailability()
            let availabilityStatus = await availability.status(
                from: request.direction.sourceLanguage,
                to: request.direction.targetLanguage
            )
            guard !Task.isCancelled, let self, self.pendingRequest?.id == request.id else {
                return
            }

            switch availabilityStatus {
            case .unsupported:
                self.pendingRequest = nil
                self.status = .failed("系统暂不支持这个中英文方向")
            case .installed:
                self.activateTranslation(for: request)
            case .supported:
                self.status = .awaitingLanguageDownload
                self.activateTranslation(for: request)
            @unknown default:
                self.pendingRequest = nil
                self.status = .failed("系统返回了未知的语言包状态")
            }
        }
    }

    private func activateTranslation(for request: TranslationRequest) {
        guard pendingRequest?.id == request.id else { return }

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

    private func cancelPendingWork() {
        debounceTask?.cancel()
        availabilityTask?.cancel()
        pendingRequest = nil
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
}
