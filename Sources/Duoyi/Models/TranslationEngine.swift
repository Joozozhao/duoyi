import Foundation

enum TranslationEngine: String, CaseIterable, Identifiable, Sendable {
    static let storageKey = "translationEngine"
    static let googleAPIKeyStorageKey = "googleTranslateAPIKey"
    static let showPhoneticsStorageKey = "showPhonetics"
    static let showAlternativesStorageKey = "showAlternatives"

    case local
    case google
    case both

    var id: String { rawValue }

    var title: String {
        switch self {
        case .local:
            "本地翻译"
        case .google:
            "Google 翻译"
        case .both:
            "双引擎对照"
        }
    }

    var shortTitle: String {
        switch self {
        case .local:
            "本地"
        case .google:
            "Google"
        case .both:
            "双引擎"
        }
    }

    var menuTitle: String {
        switch self {
        case .local:
            "本地翻译（系统内置）"
        case .google:
            "Google 翻译（在线）"
        case .both:
            "双引擎对照（本地 + Google）"
        }
    }

    var description: String {
        switch self {
        case .local:
            "使用 macOS 系统内置翻译框架，文本仅在本地处理；首次使用相应语言时系统可能提示下载语言包。"
        case .google:
            "通过在线 Google 翻译服务翻译文本，支持单词与整句快速互译并展示更多译法与词典释义。"
        case .both:
            "同时调用 macOS 本地翻译与在线 Google 翻译，一并展示两种译文与更多译法，方便对比选用。"
        }
    }

    var symbolName: String {
        switch self {
        case .local:
            "desktopcomputer"
        case .google:
            "globe"
        case .both:
            "square.2.layers.3d"
        }
    }

    var usesGoogle: Bool {
        self == .google || self == .both
    }

    var usesLocal: Bool {
        self == .local || self == .both
    }
}

enum SpeechAccent: String, CaseIterable, Identifiable, Sendable {
    static let storageKey = "speechAccent"

    case us
    case uk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .us: "美式"
        case .uk: "英式"
        }
    }

    var languageCode: String {
        switch self {
        case .us: "en-US"
        case .uk: "en-GB"
        }
    }

    var youdaoType: Int {
        switch self {
        case .us: 2
        case .uk: 1
        }
    }
}

enum SpeechVoiceSource: String, CaseIterable, Identifiable, Sendable {
    static let storageKey = "speechVoiceSource"

    case onlineFirst
    case systemOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .onlineFirst: "在线清晰"
        case .systemOnly: "仅系统本地"
        }
    }

    var description: String {
        switch self {
        case .onlineFirst:
            "优先播放高清人声与在线神经语音（已播内容自动缓存），离线或失败时无缝切回系统 Siri 增强语音。"
        case .systemOnly:
            "全程使用 macOS 本地语音合成，优先选择已安装的 Siri 神经／增强音色。"
        }
    }
}

enum CopiedItem: Equatable, Sendable {
    case source
    case translation
    case secondaryTranslation
    case sourcePhonetic
    case targetPhonetic
    case keyWord(String)
    case alternative(String)
    case sense(String)
}

enum TranslatorWindowID {
    static let pinned = "pinned-translator"
}

struct TranslationHistoryItem: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let sourceText: String
    let translatedText: String
    let secondaryTranslatedText: String
    let direction: TranslationDirection
    let timestamp: Date

    var previewTitle: String {
        let src = Self.compactPreview(sourceText)
        let dst = Self.compactPreview(translatedText.isEmpty ? secondaryTranslatedText : translatedText)
        return "\(src) → \(dst)"
    }

    private static func compactPreview(_ text: String, limit: Int = 18) -> String {
        let firstLine = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        if firstLine.count <= limit {
            return firstLine
        }
        return String(firstLine.prefix(limit)) + "…"
    }
}
