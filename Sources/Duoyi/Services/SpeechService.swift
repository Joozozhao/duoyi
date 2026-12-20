import AVFoundation
import Foundation

enum SpeakingTarget: Equatable, Sendable {
    case source
    case primaryTranslation
    case secondaryTranslation
    case word(String)
}

private actor SpeechAudioCache {
    static let shared = SpeechAudioCache()

    private let maxEntries = 64
    private var storage: [String: Data] = [:]
    private var order: [String] = []

    func data(for key: String) -> Data? {
        storage[key]
    }

    func store(_ data: Data, for key: String) {
        if storage[key] == nil {
            if storage.count >= maxEntries, let oldest = order.first {
                order.removeFirst()
                storage.removeValue(forKey: oldest)
            }
            order.append(key)
        }
        storage[key] = data
    }
}

@MainActor
final class SpeechService: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    private static let requestTimeout: TimeInterval = 4.5
    private static let browserUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)"
    private static let queryAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )
    private static let noveltyVoiceKeywords = [
        "eloquence", "super-compact", "zarvox", "bubbles", "boing", "albert",
        "badnews", "goodnews", "cellos", "bells", "bahh", "hysterical", "organ",
        "trinoids", "whisper", "deranged", "princess", "fred", "junior", "kathy", "ralph"
    ]

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    private let synthesizer = AVSpeechSynthesizer()
    private var audioPlayer: AVAudioPlayer?
    private var activePlayerID: ObjectIdentifier?
    private var playbackToken: UInt64 = 0
    private var activeUtteranceID: ObjectIdentifier?
    private var fetchTask: Task<Void, Never>?
    private var remainingChunks: [String] = []
    private var prefetchedChunkTask: Task<Data?, Never>?
    private var activeLanguageCode = "en-US"
    private var activeAccent: SpeechAccent = .us

    var onFinish: (() -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(
        _ text: String,
        isChinese: Bool,
        accent: SpeechAccent,
        voiceSource: SpeechVoiceSource
    ) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            stop()
            onFinish?()
            return
        }

        stopInternal()
        playbackToken &+= 1
        let token = playbackToken
        let languageCode = isChinese ? "zh-CN" : accent.languageCode
        activeLanguageCode = languageCode
        activeAccent = accent

        guard voiceSource == .onlineFirst else {
            speakWithSystemVoice(cleaned, languageCode: languageCode)
            return
        }

        let chunks = splitIntoSpeechChunks(cleaned, maxLength: 180)
        guard let firstChunk = chunks.first else {
            onFinish?()
            return
        }

        let isShortEnglishPhrase = !isChinese && chunks.count == 1 && cleaned.count <= 140 && !cleaned.contains(where: \.isNewline)
        remainingChunks = Array(chunks.dropFirst())

        fetchTask = Task { [weak self] in
            guard let self else { return }
            let audioData = await Self.fetchOnlineAudio(
                text: firstChunk,
                isChinese: isChinese,
                accent: accent,
                preferYoudao: isShortEnglishPhrase
            )
            guard !Task.isCancelled, self.playbackToken == token else { return }

            if let audioData, self.playAudioData(audioData, token: token) {
                self.prefetchNextChunkIfNeeded(isChinese: isChinese, accent: accent)
            } else {
                // Fallback seamlessly to best available local macOS neural voice
                self.remainingChunks = []
                self.prefetchedChunkTask?.cancel()
                self.prefetchedChunkTask = nil
                self.speakWithSystemVoice(cleaned, languageCode: languageCode)
            }
        }
    }

    func stop() {
        stopInternal()
        playbackToken &+= 1
    }

    private func stopInternal() {
        fetchTask?.cancel()
        fetchTask = nil
        prefetchedChunkTask?.cancel()
        prefetchedChunkTask = nil
        remainingChunks = []

        if let player = audioPlayer {
            player.delegate = nil
            player.stop()
            audioPlayer = nil
        }
        activePlayerID = nil

        activeUtteranceID = nil
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func playAudioData(_ data: Data, token: UInt64) -> Bool {
        guard token == playbackToken, data.count > 256 else { return false }
        do {
            let player = try AVAudioPlayer(data: data)
            guard player.duration > 0.05 else { return false }
            player.delegate = self
            player.prepareToPlay()
            audioPlayer = player
            activePlayerID = ObjectIdentifier(player)
            return player.play()
        } catch {
            return false
        }
    }

    private func prefetchNextChunkIfNeeded(isChinese: Bool, accent: SpeechAccent) {
        prefetchedChunkTask?.cancel()
        guard let nextChunk = remainingChunks.first else {
            prefetchedChunkTask = nil
            return
        }
        prefetchedChunkTask = Task {
            await Self.fetchOnlineAudio(
                text: nextChunk,
                isChinese: isChinese,
                accent: accent,
                preferYoudao: false
            )
        }
    }

    private func advanceToNextChunk(token: UInt64) {
        guard token == playbackToken else { return }
        guard !remainingChunks.isEmpty else {
            audioPlayer = nil
            onFinish?()
            return
        }

        let nextChunk = remainingChunks.removeFirst()
        let isChinese = activeLanguageCode.hasPrefix("zh")
        let accent = activeAccent
        let pendingPrefetch = prefetchedChunkTask
        prefetchedChunkTask = nil

        fetchTask = Task { [weak self] in
            guard let self else { return }
            let audioData: Data?
            if let pendingPrefetch {
                audioData = await pendingPrefetch.value
            } else {
                audioData = await Self.fetchOnlineAudio(
                    text: nextChunk,
                    isChinese: isChinese,
                    accent: accent,
                    preferYoudao: false
                )
            }

            guard !Task.isCancelled, self.playbackToken == token else { return }

            if let audioData, self.playAudioData(audioData, token: token) {
                self.prefetchNextChunkIfNeeded(isChinese: isChinese, accent: accent)
            } else {
                let tailText = ([nextChunk] + self.remainingChunks).joined(separator: " ")
                self.remainingChunks = []
                self.speakWithSystemVoice(tailText, languageCode: self.activeLanguageCode)
            }
        }
    }

    // MARK: - System Neural Voice Fallback

    private func speakWithSystemVoice(_ text: String, languageCode: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.bestSystemVoice(for: languageCode)
        let isSingleWord = !text.contains(where: \.isWhitespace) && text.count <= 24
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * (isSingleWord ? 0.90 : 0.96)
        utterance.pitchMultiplier = 1.0
        activeUtteranceID = ObjectIdentifier(utterance)
        synthesizer.speak(utterance)
    }

    private static func bestSystemVoice(for languageCode: String) -> AVSpeechSynthesisVoice? {
        let targetLower = languageCode.lowercased()
        let targetPrefix = targetLower.split(separator: "-").first.map(String.init) ?? targetLower

        let candidates = AVSpeechSynthesisVoice.speechVoices().filter { voice in
            let lang = voice.language.lowercased()
            return lang == targetLower || lang.hasPrefix(targetPrefix + "-") || lang == targetPrefix
        }

        let ranked = candidates.max { lhs, rhs in
            voiceScore(lhs, exactLang: targetLower) < voiceScore(rhs, exactLang: targetLower)
        }
        return ranked ?? AVSpeechSynthesisVoice(language: languageCode)
    }

    private static func voiceScore(_ voice: AVSpeechSynthesisVoice, exactLang: String) -> Int {
        var score = 0
        let lang = voice.language.lowercased()
        let id = voice.identifier.lowercased()

        if lang == exactLang {
            score += 400
        } else {
            score += 100
        }

        switch voice.quality {
        case .premium:
            score += 1_000
        case .enhanced:
            score += 500
        default:
            break
        }

        if id.contains("siri.natural") || id.contains("gryphon-neural") {
            score += 250
        } else if id.contains("premium") || id.contains("enhanced") {
            score += 120
        }

        if id.contains("speech.synthesis.voice.") {
            score -= 800
        }
        if noveltyVoiceKeywords.contains(where: { id.contains($0) }) {
            score -= 800
        }

        return score
    }

    // MARK: - Online Audio Fetching

    private static func fetchOnlineAudio(
        text: String,
        isChinese: Bool,
        accent: SpeechAccent,
        preferYoudao: Bool
    ) async -> Data? {
        let cacheKey = "\(isChinese ? "zh" : accent.rawValue)|\(preferYoudao ? "yd" : "gg")|\(text)"
        if let cached = await SpeechAudioCache.shared.data(for: cacheKey) {
            return cached
        }

        if preferYoudao, !isChinese {
            if let data = await fetchYoudaoAudio(text: text, accent: accent) {
                await SpeechAudioCache.shared.store(data, for: cacheKey)
                return data
            }
        }

        let googleLang = isChinese ? "zh-CN" : accent.languageCode
        if let data = await fetchGoogleTTSAudio(text: text, languageCode: googleLang) {
            await SpeechAudioCache.shared.store(data, for: cacheKey)
            return data
        }

        return nil
    }

    private static func fetchYoudaoAudio(text: String, accent: SpeechAccent) async -> Data? {
        let encoded = strictEncode(text)
        guard let url = URL(string: "https://dict.youdao.com/dictvoice?audio=\(encoded)&type=\(accent.youdaoType)") else {
            return nil
        }
        return await downloadAudio(from: url)
    }

    private static func fetchGoogleTTSAudio(text: String, languageCode: String) async -> Data? {
        let encoded = strictEncode(text)
        guard let url = URL(
            string: "https://translate.googleapis.com/translate_tts?ie=UTF-8&client=tw-ob&tl=\(languageCode)&q=\(encoded)"
        ) else {
            return nil
        }
        return await downloadAudio(from: url)
    }

    private static func downloadAudio(from url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = requestTimeout
        request.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("audio/mpeg, audio/*;q=0.9, */*;q=0.5", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await session.data(for: request)
            guard !Task.isCancelled,
                  let http = response as? HTTPURLResponse,
                  http.statusCode == 200,
                  data.count > 256 else {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }

    private static func strictEncode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: queryAllowed) ?? value
    }

    private func splitIntoSpeechChunks(_ text: String, maxLength: Int) -> [String] {
        let normalized = text
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count > maxLength else {
            return normalized.isEmpty ? [] : [normalized]
        }

        var chunks: [String] = []
        var remaining = Substring(normalized)
        let preferredBreaks: Set<Character> = [".", "!", "?", "。", "！", "？", ";", "；", ",", "，", " "]

        while remaining.count > maxLength {
            let cutoff = remaining.index(remaining.startIndex, offsetBy: maxLength)
            let window = remaining[..<cutoff]
            let splitIndex = window.lastIndex(where: { preferredBreaks.contains($0) })
                .map { remaining.index(after: $0) } ?? cutoff

            let piece = String(remaining[..<splitIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty {
                chunks.append(piece)
            }
            remaining = remaining[splitIndex...].drop(while: { $0.isWhitespace })
        }

        let tail = String(remaining).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty {
            chunks.append(tail)
        }
        return chunks
    }

    // MARK: - AVAudioPlayerDelegate

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let playerID = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, self.activePlayerID == playerID else { return }
            let token = self.playbackToken
            self.audioPlayer = nil
            self.activePlayerID = nil
            self.advanceToNextChunk(token: token)
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        let playerID = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, self.activePlayerID == playerID else { return }
            self.audioPlayer = nil
            self.activePlayerID = nil
            self.remainingChunks = []
            self.onFinish?()
        }
    }

    // MARK: - AVSpeechSynthesizerDelegate

    private func handleUtteranceEnded(id: ObjectIdentifier) {
        guard activeUtteranceID == id else { return }
        activeUtteranceID = nil
        onFinish?()
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            self?.handleUtteranceEnded(id: id)
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            self?.handleUtteranceEnded(id: id)
        }
    }
}
