import Foundation

struct GoogleTranslationResult: Sendable {
    let translatedText: String
    let sourceTransliteration: String?
    let targetTransliteration: String?
    let alternatives: [String]
    let dictionarySenses: [DictionarySense]

    init(
        translatedText: String,
        sourceTransliteration: String?,
        targetTransliteration: String?,
        alternatives: [String] = [],
        dictionarySenses: [DictionarySense] = []
    ) {
        self.translatedText = translatedText
        self.sourceTransliteration = sourceTransliteration
        self.targetTransliteration = targetTransliteration
        self.alternatives = alternatives
        self.dictionarySenses = dictionarySenses
    }
}

enum GoogleTranslateError: LocalizedError, Sendable {
    case emptyInput
    case invalidEndpoint
    case rateLimited
    case invalidAPIKey
    case httpError(statusCode: Int, message: String?)
    case networkUnavailable(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            "请输入需要翻译的内容"
        case .invalidEndpoint:
            "Google 翻译接口地址无效"
        case .rateLimited:
            "Google 限流，请稍后重试或切本地"
        case .invalidAPIKey:
            "Google Cloud API Key 无效或未开通翻译权限"
        case .httpError(let statusCode, let message):
            if let message, !message.isEmpty {
                "Google 翻译请求失败（HTTP \(statusCode)）：\(message)"
            } else {
                "Google 翻译请求失败（HTTP \(statusCode)）"
            }
        case .networkUnavailable(let detail):
            "无法连接 Google 翻译：\(detail)"
        case .invalidResponse:
            "Google 翻译返回了无法解析的结果"
        }
    }
}

enum GoogleTranslateService {
    private static let requestTimeout: TimeInterval = 6
    private static let cloudEndpoint = "https://translation.googleapis.com/language/translate/v2"
    private static let browserUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)"
    private static let formUnreservedCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    // Ephemeral session without cookies or cache prevents Google 429 block cookies from poisoning retries.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    private static let freeEndpoints: [FreeEndpoint] = [
        FreeEndpoint(
            id: "googleapis-single-dict-chrome-ex",
            url: "https://translate.googleapis.com/translate_a/single",
            client: "dict-chrome-ex",
            kind: .singleJSON
        ),
        FreeEndpoint(
            id: "clients5-single-at",
            url: "https://clients5.google.com/translate_a/single",
            client: "at",
            kind: .singleJSON
        ),
        FreeEndpoint(
            id: "googleapis-single-at",
            url: "https://translate.googleapis.com/translate_a/single",
            client: "at",
            kind: .singleJSON
        ),
        FreeEndpoint(
            id: "clients5-t-dict-chrome-ex",
            url: "https://clients5.google.com/translate_a/t",
            client: "dict-chrome-ex",
            kind: .compactArray
        ),
        FreeEndpoint(
            id: "googleapis-t-dict-chrome-ex",
            url: "https://translate.googleapis.com/translate_a/t",
            client: "dict-chrome-ex",
            kind: .compactArray
        ),
        FreeEndpoint(
            id: "googleapis-single-gtx",
            url: "https://translate.googleapis.com/translate_a/single",
            client: "gtx",
            kind: .singleJSON
        )
    ]

    static func translate(
        text: String,
        direction: TranslationDirection,
        apiKey: String = ""
    ) async throws -> GoogleTranslationResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw GoogleTranslateError.emptyInput
        }

        let cleanedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let cacheKey = GoogleEndpointState.CacheKey(
            text: trimmed,
            direction: direction,
            apiKeyFingerprint: cleanedKey.isEmpty ? 0 : cleanedKey.hashValue
        )

        if let cached = await GoogleEndpointState.shared.cachedResult(for: cacheKey) {
            return cached
        }

        let result: GoogleTranslationResult
        if !cleanedKey.isEmpty {
            result = try await translateWithCloudAPI(text: text, direction: direction, apiKey: cleanedKey)
        } else {
            result = try await translateWithFreeEndpoints(text: text, direction: direction)
        }
        await GoogleEndpointState.shared.storeResult(result, for: cacheKey)

        return result
    }

    private static func translateWithFreeEndpoints(
        text: String,
        direction: TranslationDirection
    ) async throws -> GoogleTranslationResult {
        let candidates = await GoogleEndpointState.shared.orderedEndpoints(from: freeEndpoints)
        var lastError: Error?

        for endpoint in candidates {
            try Task.checkCancellation()
            do {
                let result = try await requestFreeEndpoint(endpoint, text: text, direction: direction)
                await GoogleEndpointState.shared.markSucceeded(endpoint.id)
                return result
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as GoogleTranslateError {
                switch error {
                case .rateLimited:
                    await GoogleEndpointState.shared.markRateLimited(endpoint.id)
                case .httpError, .invalidResponse, .networkUnavailable:
                    await GoogleEndpointState.shared.markTransientFailure(endpoint.id)
                default:
                    break
                }
                lastError = error
                continue
            } catch let error as URLError {
                await GoogleEndpointState.shared.markTransientFailure(endpoint.id)
                lastError = GoogleTranslateError.networkUnavailable(error.localizedDescription)
                continue
            } catch {
                await GoogleEndpointState.shared.markTransientFailure(endpoint.id)
                lastError = error
                continue
            }
        }

        if let lastError {
            throw lastError
        }
        throw GoogleTranslateError.networkUnavailable("请检查网络连接或代理设置")
    }

    private static func requestFreeEndpoint(
        _ endpoint: FreeEndpoint,
        text: String,
        direction: TranslationDirection
    ) async throws -> GoogleTranslationResult {
        guard var components = URLComponents(string: endpoint.url) else {
            throw GoogleTranslateError.invalidEndpoint
        }

        var queryItems = [
            URLQueryItem(name: "client", value: endpoint.client),
            URLQueryItem(name: "sl", value: direction.googleSourceCode),
            URLQueryItem(name: "tl", value: direction.googleTargetCode),
            URLQueryItem(name: "ie", value: "UTF-8"),
            URLQueryItem(name: "oe", value: "UTF-8")
        ]

        if endpoint.kind == .singleJSON {
            queryItems.append(contentsOf: [
                URLQueryItem(name: "dt", value: "t"),
                URLQueryItem(name: "dt", value: "rm"),
                URLQueryItem(name: "dt", value: "bd"),
                URLQueryItem(name: "dt", value: "at"),
                URLQueryItem(name: "dj", value: "1")
            ])
        }

        components.queryItems = queryItems

        guard let url = components.url else {
            throw GoogleTranslateError.invalidEndpoint
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = requestTimeout
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = Data(("q=" + strictFormEncode(text)).utf8)

        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()

        guard let httpResponse = response as? HTTPURLResponse else {
            throw GoogleTranslateError.invalidResponse
        }

        switch httpResponse.statusCode {
        case 200:
            break
        case 429:
            throw GoogleTranslateError.rateLimited
        default:
            throw GoogleTranslateError.httpError(statusCode: httpResponse.statusCode, message: nil)
        }

        switch endpoint.kind {
        case .singleJSON:
            return try decodeSingleJSONResponse(data)
        case .compactArray:
            return try decodeCompactArrayResponse(data)
        }
    }

    private static func translateWithCloudAPI(
        text: String,
        direction: TranslationDirection,
        apiKey: String
    ) async throws -> GoogleTranslationResult {
        guard var components = URLComponents(string: cloudEndpoint) else {
            throw GoogleTranslateError.invalidEndpoint
        }
        components.queryItems = [URLQueryItem(name: "key", value: apiKey)]
        guard let url = components.url else {
            throw GoogleTranslateError.invalidEndpoint
        }

        let payload = CloudTranslateRequest(
            q: text,
            source: direction.googleSourceCode,
            target: direction.googleTargetCode,
            format: "text"
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = requestTimeout
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            throw GoogleTranslateError.networkUnavailable(error.localizedDescription)
        }

        try Task.checkCancellation()

        guard let httpResponse = response as? HTTPURLResponse else {
            throw GoogleTranslateError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            let apiMessage = (try? JSONDecoder().decode(CloudErrorEnvelope.self, from: data))?.error?.message
            if httpResponse.statusCode == 400 || httpResponse.statusCode == 403 {
                if let apiMessage, apiMessage.localizedCaseInsensitiveContains("key") {
                    throw GoogleTranslateError.invalidAPIKey
                }
                if httpResponse.statusCode == 403 {
                    throw GoogleTranslateError.invalidAPIKey
                }
            }
            if httpResponse.statusCode == 429 {
                throw GoogleTranslateError.rateLimited
            }
            throw GoogleTranslateError.httpError(statusCode: httpResponse.statusCode, message: apiMessage)
        }

        guard let decoded = try? JSONDecoder().decode(CloudTranslateResponse.self, from: data),
              let first = decoded.data.translations.first else {
            throw GoogleTranslateError.invalidResponse
        }

        return GoogleTranslationResult(
            translatedText: first.translatedText,
            sourceTransliteration: nil,
            targetTransliteration: nil
        )
    }

    private static func decodeSingleJSONResponse(_ data: Data) throws -> GoogleTranslationResult {
        guard let decoded = try? JSONDecoder().decode(GTXResponse.self, from: data) else {
            throw GoogleTranslateError.invalidResponse
        }

        let translatedSegments = decoded.sentences.compactMap(\.trans)
        guard !translatedSegments.isEmpty else {
            throw GoogleTranslateError.invalidResponse
        }

        let translatedText = translatedSegments.joined()
        let sourceTranslit = nonEmptyJoined(decoded.sentences.compactMap(\.srcTranslit))
        let targetTranslit = nonEmptyJoined(decoded.sentences.compactMap(\.translit))
        let alternatives = extractAlternatives(
            from: decoded.alternativeTranslations ?? [],
            primaryTranslation: translatedText
        )
        let dictionarySenses = extractDictionarySenses(from: decoded.dict ?? [])

        return GoogleTranslationResult(
            translatedText: translatedText,
            sourceTransliteration: sourceTranslit,
            targetTransliteration: targetTranslit,
            alternatives: alternatives,
            dictionarySenses: dictionarySenses
        )
    }

    private static func extractAlternatives(
        from groups: [GTXAlternativeGroup],
        primaryTranslation: String
    ) -> [String] {
        guard !groups.isEmpty else { return [] }

        let primaryNormalized = primaryTranslation
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        var seen = Set<String>([primaryNormalized])
        var results: [String] = []

        if groups.count == 1, let singleGroup = groups.first {
            for option in singleGroup.alternative ?? [] {
                let candidate = (option.wordPostproc ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let key = candidate.lowercased()
                guard !candidate.isEmpty, seen.insert(key).inserted else { continue }
                results.append(candidate)
                if results.count >= 4 {
                    break
                }
            }
            return results
        }

        let hasMultipleChoices = groups.contains { ($0.alternative?.count ?? 0) > 1 }
        guard hasMultipleChoices else { return [] }

        for rank in [1, 2] {
            var assembled = ""
            for (index, group) in groups.enumerated() {
                guard let alternatives = group.alternative, !alternatives.isEmpty else { continue }
                let option = rank < alternatives.count ? alternatives[rank] : alternatives[0]
                guard let piece = option.wordPostproc else { continue }
                if index > 0,
                   option.hasPrecedingSpace == true,
                   !assembled.isEmpty,
                   !assembled.hasSuffix(" "),
                   !assembled.hasSuffix("\n") {
                    assembled.append(" ")
                }
                assembled.append(piece)
            }

            let candidate = assembled.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = candidate.lowercased()
            guard !candidate.isEmpty, seen.insert(key).inserted else { continue }
            results.append(candidate)
            if results.count >= 2 {
                break
            }
        }

        return results
    }

    private static func extractDictionarySenses(from entries: [GTXDictEntry]) -> [DictionarySense] {
        var senses: [DictionarySense] = []

        for (index, entry) in entries.enumerated() {
            guard senses.count < 4 else { break }

            var seenTerms = Set<String>()
            var terms: [String] = []
            for rawTerm in entry.terms ?? [] {
                let cleaned = rawTerm.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = cleaned.lowercased()
                guard !cleaned.isEmpty, seenTerms.insert(key).inserted else { continue }
                terms.append(cleaned)
                if terms.count >= 6 {
                    break
                }
            }

            guard !terms.isEmpty else { continue }
            let posLabel = localizedPartOfSpeech(entry.pos)
            senses.append(
                DictionarySense(
                    id: "\(index)-\(posLabel)",
                    partOfSpeech: posLabel,
                    terms: terms
                )
            )
        }

        return senses
    }

    private static func localizedPartOfSpeech(_ raw: String?) -> String {
        let normalized = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "noun": return "名词"
        case "verb", "transitive verb", "intransitive verb": return "动词"
        case "auxiliary verb": return "助动词"
        case "adjective": return "形容词"
        case "adverb": return "副词"
        case "preposition": return "介词"
        case "conjunction": return "连词"
        case "pronoun": return "代词"
        case "exclamation", "interjection": return "感叹词"
        case "article": return "冠词"
        case "determiner": return "限定词"
        case "abbreviation": return "缩写"
        case "prefix": return "前缀"
        case "suffix": return "后缀"
        case "": return "释义"
        default: return normalized
        }
    }

    private static func decodeCompactArrayResponse(_ data: Data) throws -> GoogleTranslationResult {
        if let flat = try? JSONDecoder().decode([String].self, from: data) {
            let joined = flat.joined()
            guard !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw GoogleTranslateError.invalidResponse
            }
            return GoogleTranslationResult(
                translatedText: joined,
                sourceTransliteration: nil,
                targetTransliteration: nil
            )
        }

        if let nested = try? JSONDecoder().decode([[String]].self, from: data) {
            let joined = nested.compactMap(\.first).joined()
            guard !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw GoogleTranslateError.invalidResponse
            }
            return GoogleTranslationResult(
                translatedText: joined,
                sourceTransliteration: nil,
                targetTransliteration: nil
            )
        }

        throw GoogleTranslateError.invalidResponse
    }

    private static func nonEmptyJoined(_ parts: [String]) -> String? {
        let filtered = parts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !filtered.isEmpty else { return nil }
        return filtered.joined(separator: " ")
    }

    private static func strictFormEncode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: formUnreservedCharacters) ?? value
    }
}

private enum FreeEndpointKind: Sendable {
    case singleJSON
    case compactArray
}

private struct FreeEndpoint: Hashable, Sendable {
    let id: String
    let url: String
    let client: String
    let kind: FreeEndpointKind
}

private actor GoogleEndpointState {
    static let shared = GoogleEndpointState()

    struct CacheKey: Hashable, Sendable {
        let text: String
        let direction: TranslationDirection
        let apiKeyFingerprint: Int
    }

    private var cooldownUntil: [String: Date] = [:]
    private var lastSuccessfulEndpointID: String?
    private var cache: [CacheKey: GoogleTranslationResult] = [:]
    private var cacheOrder: [CacheKey] = []
    private let rateLimitCooldownDuration: TimeInterval = 300
    private let transientCooldownDuration: TimeInterval = 90
    private let maxCacheEntries = 200
    private let evictionBatchSize = 40

    func orderedEndpoints(from all: [FreeEndpoint]) -> [FreeEndpoint] {
        let now = Date()
        var active: [FreeEndpoint] = []
        var cooled: [(endpoint: FreeEndpoint, until: Date)] = []

        for endpoint in all {
            if let until = cooldownUntil[endpoint.id], until > now {
                cooled.append((endpoint, until))
            } else {
                cooldownUntil[endpoint.id] = nil
                active.append(endpoint)
            }
        }

        if let preferredID = lastSuccessfulEndpointID,
           let idx = active.firstIndex(where: { $0.id == preferredID && $0.kind == .singleJSON }),
           idx > 0 {
            let preferred = active.remove(at: idx)
            active.insert(preferred, at: 0)
        }

        cooled.sort { $0.until < $1.until }
        return active + cooled.map(\.endpoint)
    }

    func markSucceeded(_ endpointID: String) {
        cooldownUntil[endpointID] = nil
        lastSuccessfulEndpointID = endpointID
    }

    func markRateLimited(_ endpointID: String) {
        cooldownUntil[endpointID] = Date().addingTimeInterval(rateLimitCooldownDuration)
        if lastSuccessfulEndpointID == endpointID {
            lastSuccessfulEndpointID = nil
        }
    }

    func markTransientFailure(_ endpointID: String) {
        let target = Date().addingTimeInterval(transientCooldownDuration)
        if let existing = cooldownUntil[endpointID], existing > target {
            return
        }
        cooldownUntil[endpointID] = target
        if lastSuccessfulEndpointID == endpointID {
            lastSuccessfulEndpointID = nil
        }
    }

    func cachedResult(for key: CacheKey) -> GoogleTranslationResult? {
        cache[key]
    }

    func storeResult(_ result: GoogleTranslationResult, for key: CacheKey) {
        if cache[key] == nil {
            if cache.count >= maxCacheEntries {
                let countToDrop = min(evictionBatchSize, cacheOrder.count)
                for oldKey in cacheOrder.prefix(countToDrop) {
                    cache.removeValue(forKey: oldKey)
                }
                cacheOrder.removeFirst(countToDrop)
            }
            cacheOrder.append(key)
        }
        cache[key] = result
    }
}

private struct GTXResponse: Decodable {
    let sentences: [GTXSentence]
    let dict: [GTXDictEntry]?
    let alternativeTranslations: [GTXAlternativeGroup]?

    enum CodingKeys: String, CodingKey {
        case sentences
        case dict
        case alternativeTranslations = "alternative_translations"
    }
}

private struct GTXSentence: Decodable {
    let trans: String?
    let orig: String?
    let translit: String?
    let srcTranslit: String?

    enum CodingKeys: String, CodingKey {
        case trans
        case orig
        case translit
        case srcTranslit = "src_translit"
    }
}

private struct GTXDictEntry: Decodable {
    let pos: String?
    let terms: [String]?
}

private struct GTXAlternativeGroup: Decodable {
    let alternative: [GTXAlternativeOption]?
}

private struct GTXAlternativeOption: Decodable {
    let wordPostproc: String?
    let hasPrecedingSpace: Bool?

    enum CodingKeys: String, CodingKey {
        case wordPostproc = "word_postproc"
        case hasPrecedingSpace = "has_preceding_space"
    }
}

private struct CloudTranslateRequest: Encodable {
    let q: String
    let source: String
    let target: String
    let format: String
}

private struct CloudTranslateResponse: Decodable {
    let data: CloudTranslateData
}

private struct CloudTranslateData: Decodable {
    let translations: [CloudTranslation]
}

private struct CloudTranslation: Decodable {
    let translatedText: String
}

private struct CloudErrorEnvelope: Decodable {
    let error: CloudErrorBody?
}

private struct CloudErrorBody: Decodable {
    let message: String?
}
