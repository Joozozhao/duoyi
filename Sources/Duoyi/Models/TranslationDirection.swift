import Foundation

enum TranslationDirection: String, CaseIterable, Identifiable, Codable, Sendable {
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

    var googleSourceCode: String {
        switch self {
        case .chineseToEnglish: "zh-CN"
        case .englishToChinese: "en"
        }
    }

    var googleTargetCode: String {
        switch self {
        case .chineseToEnglish: "en"
        case .englishToChinese: "zh-CN"
        }
    }

    var speechLanguageCode: String {
        switch self {
        case .chineseToEnglish: "en-US"
        case .englishToChinese: "zh-CN"
        }
    }

    var sourceSpeechLanguageCode: String {
        switch self {
        case .chineseToEnglish: "zh-CN"
        case .englishToChinese: "en-US"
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

    static func detect(for text: String) -> TranslationDirection {
        var chineseCount = 0
        var latinCount = 0

        for scalar in text.unicodeScalars {
            let value = scalar.value
            if (0x3400...0x4DBF).contains(value) ||
                (0x4E00...0x9FFF).contains(value) ||
                (0xF900...0xFAFF).contains(value) ||
                (0x20000...0x2EBE0).contains(value) {
                chineseCount += 1
            } else if (65...90).contains(value) || (97...122).contains(value) {
                latinCount += 1
            }
        }

        guard chineseCount > 0 else {
            return .englishToChinese
        }
        return chineseCount * 5 >= latinCount ? .chineseToEnglish : .englishToChinese
    }
}

enum TranslationMode: Equatable {
    case automatic
    case fixed(TranslationDirection)
}

enum TranslationStatus: Equatable {
    case idle
    case pendingTranslation
    case readyToTranslate
    case checkingAvailability
    case awaitingLanguageDownload
    case translating
    case translatingOnline
    case translatingDual
    case completed
    case partialCompleted(String)
    case copied
    case phoneticCopied
    case failed(String)

    var message: String {
        switch self {
        case .idle:
            "等待输入"
        case .pendingTranslation:
            "准备翻译…"
        case .readyToTranslate:
            "按 ⌘↩ 翻译"
        case .checkingAvailability:
            "正在检查系统语言包…"
        case .awaitingLanguageDownload:
            "首次使用会请求下载语言包"
        case .translating:
            "正在翻译…"
        case .translatingOnline:
            "正在通过 Google 翻译…"
        case .translatingDual:
            "双引擎正在翻译…"
        case .completed:
            "翻译完成"
        case .partialCompleted(let message):
            message
        case .copied:
            "译文已复制"
        case .phoneticCopied:
            "音标已复制"
        case .failed(let message):
            message
        }
    }

    var symbolName: String {
        switch self {
        case .idle:
            "circle"
        case .pendingTranslation:
            "ellipsis.circle"
        case .readyToTranslate:
            "keyboard"
        case .checkingAvailability, .awaitingLanguageDownload, .translating, .translatingOnline, .translatingDual:
            "arrow.triangle.2.circlepath"
        case .completed:
            "checkmark.circle.fill"
        case .partialCompleted:
            "checkmark.circle"
        case .copied, .phoneticCopied:
            "doc.on.doc.fill"
        case .failed:
            "exclamationmark.triangle.fill"
        }
    }
}

extension String {
    var containsChineseCharacters: Bool {
        unicodeScalars.contains { scalar in
            let value = scalar.value
            return (0x3400...0x4DBF).contains(value) ||
                (0x4E00...0x9FFF).contains(value) ||
                (0xF900...0xFAFF).contains(value) ||
                (0x20000...0x2EBE0).contains(value)
        }
    }

    var isPredominantlyChinese: Bool {
        TranslationDirection.detect(for: self) == .chineseToEnglish
    }

    var hasCollapsibleLineBreaks: Bool {
        let normalized = self
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.contains("\n") else { return false }
        let paragraphs = normalized.replacingOccurrences(
            of: #"\n[ \t]*\n+"#,
            with: "\u{0000}",
            options: .regularExpression
        )
        return paragraphs.contains("\n")
    }

    func collapsingHardLineBreaks() -> String {
        let normalized = self
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return "" }

        let placeholder = "\u{E000}PARA\u{E000}"
        let withPlaceholders = normalized.replacingOccurrences(
            of: #"\n[ \t]*\n+"#,
            with: placeholder,
            options: .regularExpression
        )

        let paragraphs = withPlaceholders.components(separatedBy: placeholder).map { paragraph -> String in
            var text = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            // Merge hyphenated line wraps like "trans-\nlation" -> "translation"
            text = text.replacingOccurrences(
                of: #"([A-Za-z])-[ \t]*\n[ \t]*([a-z])"#,
                with: "$1$2",
                options: .regularExpression
            )
            // Merge CJK line breaks without introducing spaces
            text = text.replacingOccurrences(
                of: #"([\p{Han}，。！？；：、（）《》“”‘’【】])[ \t]*\n[ \t]*([\p{Han}，。！？；：、（）《》“”‘’【】])"#,
                with: "$1$2",
                options: .regularExpression
            )
            // Merge remaining single line breaks into a single space
            text = text.replacingOccurrences(
                of: #"[ \t]*\n[ \t]*"#,
                with: " ",
                options: .regularExpression
            )
            text = text.replacingOccurrences(
                of: #"[ \t]{2,}"#,
                with: " ",
                options: .regularExpression
            )
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return paragraphs
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }
}
