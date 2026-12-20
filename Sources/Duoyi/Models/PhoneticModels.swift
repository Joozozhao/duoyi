import Foundation

struct HighlightRange: Equatable, Sendable {
    let location: Int
    let length: Int

    var nsRange: NSRange {
        NSRange(location: location, length: length)
    }
}

struct KeyWordPhonetic: Identifiable, Equatable, Sendable {
    let id: String
    let surfaceWord: String
    let displayWord: String
    let compactIPA: String
    let fullIPA: String
    let ranges: [HighlightRange]
}

enum PhoneticContent: Equatable, Sendable {
    case inline(String)
    case keyWords([KeyWordPhonetic])

    var highlightRanges: [HighlightRange] {
        switch self {
        case .inline:
            []
        case .keyWords(let items):
            items.flatMap(\.ranges)
        }
    }

    var copyableSummary: String {
        switch self {
        case .inline(let text):
            text
        case .keyWords(let items):
            items
                .map { "\($0.displayWord) \($0.compactIPA)" }
                .joined(separator: "\n")
        }
    }
}

struct DictionarySense: Identifiable, Equatable, Sendable {
    let id: String
    let partOfSpeech: String
    let terms: [String]
}
