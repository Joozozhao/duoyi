import Foundation

enum TranslationDirection: String, CaseIterable, Identifiable, Sendable {
    case chineseToEnglish
    case englishToChinese

    var id: String { rawValue }

    var sourceLanguage: Locale.Language {
        switch self {
        case .chineseToEnglish:
            Locale.Language(identifier: "zh-Hans")
        case .englishToChinese:
            Locale.Language(identifier: "en")
        }
    }

    var targetLanguage: Locale.Language {
        switch self {
        case .chineseToEnglish:
            Locale.Language(identifier: "en")
        case .englishToChinese:
            Locale.Language(identifier: "zh-Hans")
        }
    }

    var sourceTitle: String {
        switch self {
        case .chineseToEnglish: "中文"
        case .englishToChinese: "English"
        }
    }

    var targetTitle: String {
        switch self {
        case .chineseToEnglish: "English"
        case .englishToChinese: "中文"
        }
    }

    var sourcePlaceholder: String {
        switch self {
        case .chineseToEnglish: "输入或粘贴中文…"
        case .englishToChinese: "Type or paste English…"
        }
    }

    var targetPlaceholder: String {
        switch self {
        case .chineseToEnglish: "English translation appears here"
        case .englishToChinese: "中文译文会显示在这里"
        }
    }

    var menuTitle: String {
        "\(sourceTitle) → \(targetTitle)"
    }

    var swapped: TranslationDirection {
        switch self {
        case .chineseToEnglish: .englishToChinese
        case .englishToChinese: .chineseToEnglish
        }
    }
}

enum TranslationMode: Equatable {
    case automatic
    case fixed(TranslationDirection)
}

enum TranslationStatus: Equatable {
    case idle
    case checkingAvailability
    case awaitingLanguageDownload
    case translating
    case completed
    case copied
    case failed(String)

    var message: String {
        switch self {
        case .idle:
            "等待输入"
        case .checkingAvailability:
            "正在检查系统语言包…"
        case .awaitingLanguageDownload:
            "首次使用会请求下载语言包"
        case .translating:
            "正在翻译…"
        case .completed:
            "翻译完成"
        case .copied:
            "译文已复制"
        case .failed(let message):
            message
        }
    }

    var symbolName: String {
        switch self {
        case .idle:
            "circle"
        case .checkingAvailability, .awaitingLanguageDownload, .translating:
            "arrow.triangle.2.circlepath"
        case .completed:
            "checkmark.circle.fill"
        case .copied:
            "doc.on.doc.fill"
        case .failed:
            "exclamationmark.triangle.fill"
        }
    }
}

extension String {
    var containsChineseCharacters: Bool {
        unicodeScalars.contains {
            (0x3400...0x4DBF).contains($0.value) ||
            (0x4E00...0x9FFF).contains($0.value) ||
            (0xF900...0xFAFF).contains($0.value)
        }
    }
}
