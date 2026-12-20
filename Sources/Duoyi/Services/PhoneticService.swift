import CoreServices
import Foundation
import NaturalLanguage

actor PhoneticService {
    static let shared = PhoneticService()

    struct EnglishIPA: Sendable {
        let bre: String?
        let ame: String?
    }

    private struct EntryLookupResult: Sendable {
        let headword: String?
        let ipa: EnglishIPA
    }

    private struct ValidatedWordIPA: Sendable {
        let headword: String
        let ipa: EnglishIPA
    }

    private struct KeywordCandidate {
        let surfaceWord: String
        let displayWord: String
        let compactIPA: String
        let fullIPA: String
        let lemma: String
        let score: Int
        let firstOrder: Int
        var ranges: [HighlightRange]
    }

    private var dcsCache: [String: EntryLookupResult?] = [:]
    private var dcsCacheOrder: [String] = []
    private var validatedWordCache: [String: ValidatedWordIPA?] = [:]
    private var validatedWordCacheOrder: [String] = []
    private let maxCacheEntries = 2_000
    private let cacheEvictionBatch = 400
    private let maxInlineInputLength = 100

    func prewarm() {
        _ = lookupEntryResult("hello")
    }

    func analyze(
        for text: String,
        isChinese: Bool,
        googleHint: String? = nil
    ) -> PhoneticContent? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        let normalizedHint = normalizeHint(googleHint)

        if isChinese {
            guard trimmed.count <= maxInlineInputLength,
                  let pinyin = chinesePinyin(for: trimmed, googleHint: normalizedHint) else {
                return nil
            }
            return .inline(pinyin)
        }

        let rawWords = trimmed.split(whereSeparator: { $0.isWhitespace })
        let isShortEnglish =
            trimmed.count <= maxInlineInputLength &&
            !trimmed.contains(where: \.isNewline) &&
            rawWords.count <= 10

        if isShortEnglish {
            guard let inlineIPA = englishPhonetic(for: trimmed, googleHint: normalizedHint) else {
                return nil
            }
            return .inline(inlineIPA)
        }

        guard containsASCIIAlphabet(text) else {
            return nil
        }

        let keywords = extractKeyWordPhonetics(in: text, limit: 8)
        return keywords.isEmpty ? nil : .keyWords(keywords)
    }

    func phonetic(
        for text: String,
        isChinese: Bool,
        googleHint: String? = nil
    ) -> String? {
        guard let content = analyze(for: text, isChinese: isChinese, googleHint: googleHint) else {
            return nil
        }
        if case .inline(let inlineText) = content {
            return inlineText
        }
        return nil
    }

    // MARK: - Long paragraph keyword IPA extraction

    private func extractKeyWordPhonetics(in originalText: String, limit: Int) -> [KeyWordPhonetic] {
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .lemma])
        tagger.string = originalText
        let fullRange = originalText.startIndex..<originalText.endIndex
        tagger.setLanguage(.english, range: fullRange)

        struct RawGroup {
            let surfaceWord: String
            let lemma: String
            let score: Int
            let firstOrder: Int
            var ranges: [HighlightRange]
        }

        let options: NLTagger.Options = [.omitPunctuation, .omitWhitespace, .omitOther]
        let lexicalTags = tagger.tags(
            in: fullRange,
            unit: .word,
            scheme: .lexicalClass,
            options: options
        )

        var groupsByLemma: [String: RawGroup] = [:]
        var tokenOrder = 0

        for (tag, range) in lexicalTags {
            defer { tokenOrder += 1 }
            guard let tag else { continue }

            let word = String(originalText[range])
            let lower = word.lowercased()
            guard word.count >= 5,
                  word.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "-") }) else {
                continue
            }

            // Skip likely mid-sentence proper nouns while allowing sentence-initial capitalized words.
            if word.first?.isUppercase == true && !isAtSentenceStart(range.lowerBound, in: originalText) {
                continue
            }

            let posBonus: Int
            switch tag {
            case .noun: posBonus = 4
            case .adjective: posBonus = 4
            case .verb: posBonus = 3
            case .adverb: posBonus = 2
            default: continue
            }

            let (lemmaTag, _) = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma)
            let lemma = (lemmaTag?.rawValue ?? lower).lowercased()

            guard !Self.elementaryStopWords.contains(lower),
                  !Self.elementaryStopWords.contains(lemma) else {
                continue
            }

            let nsRange = NSRange(range, in: originalText)
            guard nsRange.location != NSNotFound, nsRange.length > 0 else {
                continue
            }
            let highlight = HighlightRange(location: nsRange.location, length: nsRange.length)

            if var existing = groupsByLemma[lemma] {
                existing.ranges.append(highlight)
                groupsByLemma[lemma] = existing
                continue
            }

            var score = posBonus + min(word.count, 14)
            if Self.complexSuffixes.contains(where: { lemma.hasSuffix($0) || lower.hasSuffix($0) }) {
                score += 3
            }

            groupsByLemma[lemma] = RawGroup(
                surfaceWord: word,
                lemma: lemma,
                score: score,
                firstOrder: tokenOrder,
                ranges: [highlight]
            )
        }

        let rankedGroups = groupsByLemma.values.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.firstOrder < rhs.firstOrder
        }

        var selected: [KeywordCandidate] = []
        selected.reserveCapacity(limit)

        for group in rankedGroups {
            guard selected.count < limit else { break }
            guard let validated = lookupValidatedWordIPA(surface: group.surfaceWord, lemma: group.lemma),
                  let compact = validated.ipa.ame ?? validated.ipa.bre,
                  !compact.isEmpty,
                  let full = formatEntryIPA(validated.ipa) else {
                continue
            }

            selected.append(
                KeywordCandidate(
                    surfaceWord: group.surfaceWord,
                    displayWord: validated.headword,
                    compactIPA: "/\(compact)/",
                    fullIPA: full,
                    lemma: group.lemma,
                    score: group.score,
                    firstOrder: group.firstOrder,
                    ranges: group.ranges
                )
            )
        }

        return selected
            .sorted { $0.firstOrder < $1.firstOrder }
            .map { candidate in
                KeyWordPhonetic(
                    id: candidate.lemma,
                    surfaceWord: candidate.surfaceWord,
                    displayWord: candidate.displayWord,
                    compactIPA: candidate.compactIPA,
                    fullIPA: candidate.fullIPA,
                    ranges: candidate.ranges
                )
            }
    }

    private func isAtSentenceStart(_ index: String.Index, in text: String) -> Bool {
        var cursor = index
        while cursor > text.startIndex {
            cursor = text.index(before: cursor)
            let ch = text[cursor]
            if ch.isWhitespace && !ch.isNewline {
                continue
            }
            return ch == "." || ch == "!" || ch == "?" || ch.isNewline || ch == "\"" || ch == "“"
        }
        return true
    }

    private func lookupValidatedWordIPA(surface: String, lemma: String) -> ValidatedWordIPA? {
        let surfaceLower = surface.lowercased()
        let lemmaLower = lemma.lowercased()
        let cacheKey = "\(surfaceLower)|\(lemmaLower)"

        if let cached = validatedWordCache[cacheKey] {
            return cached
        }

        var resolved: ValidatedWordIPA?
        let queries = surfaceLower == lemmaLower ? [surfaceLower] : [surfaceLower, lemmaLower]

        for query in queries {
            if let hit = queryValidatedDCS(query, surfaceLower: surfaceLower, lemmaLower: lemmaLower) {
                resolved = hit
                break
            }
        }

        if resolved == nil {
            if let fallback = Self.pinyinShadowedEnglishIPA[surfaceLower] {
                resolved = ValidatedWordIPA(headword: surfaceLower, ipa: fallback)
            } else if let fallback = Self.pinyinShadowedEnglishIPA[lemmaLower] {
                resolved = ValidatedWordIPA(headword: lemmaLower, ipa: fallback)
            }
        }

        if validatedWordCache[cacheKey] == nil {
            if validatedWordCache.count >= maxCacheEntries {
                let dropCount = min(cacheEvictionBatch, validatedWordCacheOrder.count)
                for oldKey in validatedWordCacheOrder.prefix(dropCount) {
                    validatedWordCache.removeValue(forKey: oldKey)
                }
                validatedWordCacheOrder.removeFirst(dropCount)
            }
            validatedWordCacheOrder.append(cacheKey)
        }
        validatedWordCache[cacheKey] = resolved
        return resolved
    }

    private func queryValidatedDCS(
        _ term: String,
        surfaceLower: String,
        lemmaLower: String
    ) -> ValidatedWordIPA? {
        let cfTerm = term as CFString
        let length = CFStringGetLength(cfTerm)
        guard length > 0,
              let raw = DCSCopyTextDefinition(nil, cfTerm, CFRangeMake(0, length))?.takeRetainedValue() as String? else {
            return nil
        }

        let segments = raw.components(separatedBy: "|")
        guard segments.count >= 2 else {
            return nil
        }

        let headSegment = segments[0].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !headSegment.containsChineseCharacters,
              let baseHeadword = extractBaseHeadword(from: headSegment) else {
            return nil
        }

        let acceptableHeads = acceptableHeadwords(surfaceLower: surfaceLower, lemmaLower: lemmaLower)
        guard acceptableHeads.contains(baseHeadword) else {
            return nil
        }

        let phoneticSegment = segments[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard let ipa = parsePhoneticSegment(phoneticSegment) else {
            return nil
        }

        return ValidatedWordIPA(headword: baseHeadword, ipa: ipa)
    }

    private func extractBaseHeadword(from headSegment: String) -> String? {
        guard let firstToken = headSegment.split(whereSeparator: { $0.isWhitespace }).first else {
            return nil
        }
        let cleaned = String(firstToken)
            .trimmingCharacters(in: CharacterSet.letters.union(CharacterSet(charactersIn: "-")).inverted)
            .lowercased()

        guard !cleaned.isEmpty,
              let firstScalar = cleaned.unicodeScalars.first,
              (97...122).contains(firstScalar.value),
              cleaned.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "-") }) else {
            return nil
        }
        return cleaned
    }

    private func acceptableHeadwords(surfaceLower: String, lemmaLower: String) -> Set<String> {
        var forms: Set<String> = [surfaceLower, lemmaLower]
        for base in [surfaceLower, lemmaLower] {
            if base.hasSuffix("ize") {
                forms.insert(String(base.dropLast(3)) + "ise")
            } else if base.hasSuffix("ise") {
                forms.insert(String(base.dropLast(3)) + "ize")
            } else if base.hasSuffix("ization") {
                forms.insert(String(base.dropLast(7)) + "isation")
            } else if base.hasSuffix("isation") {
                forms.insert(String(base.dropLast(7)) + "ization")
            }
        }
        return forms
    }

    // MARK: - Chinese Pinyin

    private func chinesePinyin(for text: String, googleHint: String?) -> String? {
        guard text.containsChineseCharacters else {
            return nil
        }

        if let googleHint {
            return googleHint
        }

        let mutable = NSMutableString(string: text) as CFMutableString
        guard CFStringTransform(mutable, nil, kCFStringTransformMandarinLatin, false) else {
            return nil
        }

        let raw = (mutable as String)
        let cleaned = cleanPinyinSpacing(raw)
        guard !cleaned.isEmpty, cleaned != text else {
            return nil
        }
        return cleaned
    }

    private func cleanPinyinSpacing(_ input: String) -> String {
        var result = input.replacingOccurrences(
            of: #"\s+"#,
            with: " ",
            options: .regularExpression
        )
        result = result.replacingOccurrences(
            of: #"\s*([，。！？；：、（）《》“”‘’,.!?;:()\[\]])\s*"#,
            with: "$1",
            options: .regularExpression
        )
        result = result.replacingOccurrences(
            of: #"([,.!?;:])(?=[A-Za-z\u{00C0}-\u{024F}])"#,
            with: "$1 ",
            options: .regularExpression
        )
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Short English IPA

    private func englishPhonetic(for text: String, googleHint: String?) -> String? {
        guard !text.isPredominantlyChinese, containsASCIIAlphabet(text) else {
            return nil
        }

        let outerPunctuation = CharacterSet(charactersIn: "\"'“”‘’.,!?;:()[]{}")
        let cleaned = text.trimmingCharacters(in: outerPunctuation)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            return nil
        }

        let rawWords = cleaned.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !rawWords.isEmpty else {
            return nil
        }

        if !cleaned.contains(where: \.isNewline), rawWords.count <= 4 {
            if let entry = lookupEntryResult(cleaned), let formatted = formatEntryIPA(entry.ipa) {
                if rawWords.count == 1, let head = entry.headword {
                    let wordLower = cleaned.lowercased()
                    let acceptable = acceptableHeadwords(surfaceLower: wordLower, lemmaLower: wordLower)
                    let sameWithoutHyphen = head.replacingOccurrences(of: "-", with: "") ==
                        wordLower.replacingOccurrences(of: "-", with: "")
                    if !acceptable.contains(head) && !sameWithoutHyphen {
                        return "原型 \(head) · \(formatted)"
                    }
                }
                return formatted
            }
        }

        if !cleaned.contains(where: \.isNewline), (2...10).contains(rawWords.count) {
            if let googleHint {
                return "/\(googleHint)/"
            }
            if let stitched = stitchSentenceIPA(tokens: rawWords) {
                return stitched
            }
        }

        if let googleHint {
            return "/\(googleHint)/"
        }

        return nil
    }

    private func formatEntryIPA(_ ipa: EnglishIPA) -> String? {
        let bre = ipa.bre?.trimmingCharacters(in: .whitespacesAndNewlines)
        let ame = ipa.ame?.trimmingCharacters(in: .whitespacesAndNewlines)

        if let bre, !bre.isEmpty, let ame, !ame.isEmpty {
            if bre == ame {
                return "/\(ame)/"
            }
            if bre.count + ame.count <= 48 {
                return "英 /\(bre)/  美 /\(ame)/"
            }
            return "/\(ame)/"
        }

        if let single = ame ?? bre, !single.isEmpty {
            return "/\(single)/"
        }
        return nil
    }

    private func stitchSentenceIPA(tokens: [String]) -> String? {
        let trailingPunctuation = CharacterSet(charactersIn: ",.?!;:")
        let leadingPunctuation = CharacterSet(charactersIn: "\"'“”‘’([")
        let closingPunctuation = CharacterSet(charactersIn: "\"'“”‘’)]")

        var wordCount = 0
        var matchedCount = 0
        var renderedParts: [String] = []

        for token in tokens {
            let trimmedLead = token.trimmingCharacters(in: leadingPunctuation)
            var core = trimmedLead
            var trailing = ""

            while let last = core.unicodeScalars.last,
                  trailingPunctuation.contains(last) || closingPunctuation.contains(last) {
                if trailingPunctuation.contains(last) {
                    trailing.insert(Character(last), at: trailing.startIndex)
                }
                core.unicodeScalars.removeLast()
            }

            guard !core.isEmpty, containsASCIIAlphabet(core) else {
                continue
            }

            wordCount += 1
            if let ipa = lookupEntryIPA(core), let preferred = ipa.ame ?? ipa.bre, !preferred.isEmpty {
                matchedCount += 1
                renderedParts.append("\(preferred)\(trailing)")
            } else {
                renderedParts.append("\(core)\(trailing)")
            }
        }

        guard wordCount > 0, matchedCount > 0 else {
            return nil
        }

        let ratio = Double(matchedCount) / Double(wordCount)
        guard ratio >= 0.7 else {
            return nil
        }

        return "/\(renderedParts.joined(separator: " "))/"
    }

    private func lookupEntryIPA(_ term: String) -> EnglishIPA? {
        lookupEntryResult(term)?.ipa
    }

    private func lookupEntryResult(_ term: String) -> EntryLookupResult? {
        let normalized = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }

        let cacheKey = normalized.lowercased()
        if let cached = dcsCache[cacheKey] {
            return cached
        }

        var resolved: EntryLookupResult? = queryDCS(normalized)
        if resolved == nil, normalized != cacheKey {
            resolved = queryDCS(cacheKey)
        }
        if resolved == nil, let fallback = Self.pinyinShadowedEnglishIPA[cacheKey] {
            resolved = EntryLookupResult(headword: cacheKey, ipa: fallback)
        }

        if dcsCache[cacheKey] == nil {
            if dcsCache.count >= maxCacheEntries {
                let dropCount = min(cacheEvictionBatch, dcsCacheOrder.count)
                for oldKey in dcsCacheOrder.prefix(dropCount) {
                    dcsCache.removeValue(forKey: oldKey)
                }
                dcsCacheOrder.removeFirst(dropCount)
            }
            dcsCacheOrder.append(cacheKey)
        }
        dcsCache[cacheKey] = resolved
        return resolved
    }

    private func queryDCS(_ term: String) -> EntryLookupResult? {
        let cfTerm = term as CFString
        let length = CFStringGetLength(cfTerm)
        guard length > 0,
              let raw = DCSCopyTextDefinition(nil, cfTerm, CFRangeMake(0, length))?.takeRetainedValue() as String? else {
            return nil
        }
        return parseEnglishDictionaryDefinition(raw)
    }

    private func parseEnglishDictionaryDefinition(_ raw: String) -> EntryLookupResult? {
        let segments = raw.components(separatedBy: "|")
        guard segments.count >= 2 else {
            return nil
        }

        let headword = segments[0].trimmingCharacters(in: .whitespacesAndNewlines)
        guard let firstScalar = headword.unicodeScalars.first,
              (65...90).contains(firstScalar.value) || (97...122).contains(firstScalar.value),
              !headword.containsChineseCharacters else {
            return nil
        }

        let phoneticSegment = segments[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard let ipa = parsePhoneticSegment(phoneticSegment) else {
            return nil
        }
        let baseHeadword = extractBaseHeadword(from: headword)
        return EntryLookupResult(headword: baseHeadword, ipa: ipa)
    }

    private func parsePhoneticSegment(_ phoneticSegment: String) -> EnglishIPA? {
        if phoneticSegment.contains("BrE") || phoneticSegment.contains("AmE") {
            let bre = extractPrimaryIPA(marker: "BrE", in: phoneticSegment)
            let ame = extractPrimaryIPA(marker: "AmE", in: phoneticSegment)
            guard bre != nil || ame != nil else {
                return nil
            }
            return EnglishIPA(bre: bre, ame: ame)
        }

        // Fallback for dictionaries that emit plain IPA without BrE/AmE markers.
        guard !phoneticSegment.containsChineseCharacters else {
            return nil
        }
        let firstVariant = phoneticSegment
            .components(separatedBy: ",")
            .first?
            .trimmingCharacters(in: CharacterSet(charactersIn: "/; "))
        guard let firstVariant,
              !firstVariant.isEmpty,
              firstVariant.count <= 40,
              containsIPASymbols(firstVariant) else {
            return nil
        }
        return EnglishIPA(bre: nil, ame: firstVariant)
    }

    private func extractPrimaryIPA(marker: String, in text: String) -> String? {
        guard let markerRange = text.range(of: marker) else {
            return nil
        }

        var remainder = text[markerRange.upperBound...]
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let nextMarkerRange = remainder.range(of: marker == "BrE" ? "AmE" : "BrE") {
            remainder = String(remainder[..<nextMarkerRange.lowerBound])
        }

        let firstVariant = remainder
            .components(separatedBy: ",")
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let firstVariant, !firstVariant.isEmpty else {
            return nil
        }

        let cleaned = firstVariant.trimmingCharacters(in: CharacterSet(charactersIn: "/; "))
        return cleaned.isEmpty ? nil : cleaned
    }

    private func containsIPASymbols(_ string: String) -> Bool {
        string.unicodeScalars.contains { scalar in
            (0x0250...0x02AF).contains(scalar.value) ||
            scalar.value == 0x02C8 ||
            scalar.value == 0x02CC ||
            scalar.value == 0x02D0 ||
            scalar.value == 0x00E6 ||
            scalar.value == 0x00F0 ||
            scalar.value == 0x014B ||
            scalar.value == 0x03B8
        }
    }

    private func normalizeHint(_ hint: String?) -> String? {
        guard let hint else { return nil }
        let collapsed = hint
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return collapsed.isEmpty ? nil : collapsed
    }

    private func containsASCIIAlphabet(_ string: String) -> Bool {
        string.unicodeScalars.contains {
            (65...90).contains($0.value) || (97...122).contains($0.value)
        }
    }

    // MARK: - Curated tables

    private static let complexSuffixes = [
        "tion", "sion", "ment", "ness", "ity", "ous", "ive", "able", "ible",
        "ical", "logy", "graphy", "ize", "ise", "ate", "ance", "ence", "ary",
        "ory", "ic", "ism", "ist"
    ]

    private static let elementaryStopWords: Set<String> = [
        "about", "above", "across", "after", "again", "against", "almost", "alone", "along", "already",
        "always", "among", "another", "answer", "anyone", "anything", "around", "because", "become", "before",
        "begin", "behind", "being", "below", "between", "beyond", "better", "bring", "build", "business",
        "cannot", "carry", "cause", "certain", "change", "check", "child", "children", "clean", "clear",
        "close", "color", "could", "country", "course", "cover", "create", "daily", "dinner", "different",
        "during", "early", "earth", "either", "enough", "enter", "every", "everyone", "everything", "example",
        "family", "father", "feeling", "final", "first", "follow", "found", "friend", "front", "further",
        "future", "general", "getting", "given", "going", "great", "green", "ground", "group", "happy",
        "having", "heard", "heavy", "hello", "helps", "helpful", "higher", "house", "however", "human",
        "hundred", "important", "inside", "instead", "interest", "issue", "items", "itself", "known", "large",
        "later", "learn", "least", "leave", "level", "light", "likely", "little", "living", "local",
        "longer", "looking", "making", "maybe", "means", "member", "might", "minute", "model", "modern",
        "money", "month", "morning", "mostly", "mother", "mouse", "moved", "moving", "music", "myself",
        "named", "natural", "nearly", "needed", "needs", "never", "newer", "newly", "night", "nothing",
        "notice", "number", "often", "older", "order", "other", "others", "outside", "paper", "parent",
        "parts", "party", "people", "person", "phone", "place", "places", "plant", "please", "point",
        "possible", "power", "present", "pretty", "price", "problem", "program", "provide", "public", "quick",
        "quite", "rather", "reach", "ready", "really", "reason", "record", "return", "right", "river",
        "rooms", "round", "running", "school", "second", "seems", "sense", "serve", "service", "seven",
        "several", "shall", "share", "short", "should", "shown", "shows", "sides", "simple", "simply",
        "since", "single", "sister", "small", "smaller", "smile", "someone", "something", "sometimes", "sorry",
        "sound", "south", "space", "speak", "special", "spend", "stand", "start", "state", "still",
        "stood", "store", "story", "street", "strong", "study", "stuff", "style", "subject", "support",
        "system", "table", "taken", "takes", "taking", "teach", "thank", "thanks", "their", "theirs",
        "there", "these", "thing", "things", "think", "third", "those", "though", "thought", "three",
        "through", "times", "today", "together", "tomorrow", "total", "toward", "towards", "tried", "tries",
        "truly", "trying", "turned", "under", "until", "using", "usually", "value", "values", "various",
        "video", "voice", "waiting", "wants", "watch", "water", "weeks", "welcome", "where", "whether",
        "which", "while", "white", "whole", "whose", "window", "within", "without", "woman", "women",
        "wonder", "words", "worked", "working", "works", "world", "would", "write", "written", "wrong",
        "years", "yellow", "yesterday", "young", "yours", "yourself"
    ]

    // On Chinese macOS locales, DCSCopyTextDefinition prioritizes Chinese dictionaries when an
    // English spelling coincides with a Hanyu Pinyin syllable (e.g. "you", "he", "she", "me", "can").
    private static let pinyinShadowedEnglishIPA: [String: EnglishIPA] = [
        "a": EnglishIPA(bre: "ə", ame: "ə"),
        "ai": EnglishIPA(bre: "ˌeɪ ˈaɪ", ame: "ˌeɪ ˈaɪ"),
        "an": EnglishIPA(bre: "ən", ame: "ən"),
        "ban": EnglishIPA(bre: "bæn", ame: "bæn"),
        "bang": EnglishIPA(bre: "bæŋ", ame: "bæŋ"),
        "ben": EnglishIPA(bre: "bɛn", ame: "bɛn"),
        "bin": EnglishIPA(bre: "bɪn", ame: "bɪn"),
        "can": EnglishIPA(bre: "kæn", ame: "kæn"),
        "cans": EnglishIPA(bre: "kænz", ame: "kænz"),
        "chan": EnglishIPA(bre: "tʃæn", ame: "tʃæn"),
        "chi": EnglishIPA(bre: "kaɪ", ame: "kaɪ"),
        "dan": EnglishIPA(bre: "dæn", ame: "dæn"),
        "den": EnglishIPA(bre: "dɛn", ame: "dɛn"),
        "die": EnglishIPA(bre: "daɪ", ame: "daɪ"),
        "dies": EnglishIPA(bre: "daɪz", ame: "daɪz"),
        "ding": EnglishIPA(bre: "dɪŋ", ame: "dɪŋ"),
        "dong": EnglishIPA(bre: "dɒŋ", ame: "dɔŋ"),
        "dun": EnglishIPA(bre: "dʌn", ame: "dʌn"),
        "duo": EnglishIPA(bre: "ˈdjuːəʊ", ame: "ˈduoʊ"),
        "en": EnglishIPA(bre: "ɛn", ame: "ɛn"),
        "er": EnglishIPA(bre: "ɜː", ame: "ər"),
        "fan": EnglishIPA(bre: "fæn", ame: "fæn"),
        "fans": EnglishIPA(bre: "fænz", ame: "fænz"),
        "fang": EnglishIPA(bre: "fæŋ", ame: "fæŋ"),
        "fen": EnglishIPA(bre: "fɛn", ame: "fɛn"),
        "gang": EnglishIPA(bre: "ɡæŋ", ame: "ɡæŋ"),
        "gun": EnglishIPA(bre: "ɡʌn", ame: "ɡʌn"),
        "guns": EnglishIPA(bre: "ɡʌnz", ame: "ɡʌnz"),
        "ha": EnglishIPA(bre: "hɑː", ame: "hɑ"),
        "hang": EnglishIPA(bre: "hæŋ", ame: "hæŋ"),
        "he": EnglishIPA(bre: "hiː", ame: "hi"),
        "hen": EnglishIPA(bre: "hɛn", ame: "hɛn"),
        "hens": EnglishIPA(bre: "hɛnz", ame: "hɛnz"),
        "ken": EnglishIPA(bre: "kɛn", ame: "kɛn"),
        "la": EnglishIPA(bre: "lɑː", ame: "lɑ"),
        "lei": EnglishIPA(bre: "leɪ", ame: "leɪ"),
        "lie": EnglishIPA(bre: "laɪ", ame: "laɪ"),
        "lies": EnglishIPA(bre: "laɪz", ame: "laɪz"),
        "lo": EnglishIPA(bre: "ləʊ", ame: "loʊ"),
        "long": EnglishIPA(bre: "lɒŋ", ame: "lɔŋ"),
        "ma": EnglishIPA(bre: "mɑː", ame: "mɑ"),
        "man": EnglishIPA(bre: "mæn", ame: "mæn"),
        "me": EnglishIPA(bre: "miː", ame: "mi"),
        "men": EnglishIPA(bre: "mɛn", ame: "mɛn"),
        "mi": EnglishIPA(bre: "miː", ame: "mi"),
        "min": EnglishIPA(bre: "mɪn", ame: "mɪn"),
        "mu": EnglishIPA(bre: "mjuː", ame: "mju"),
        "na": EnglishIPA(bre: "nɑː", ame: "nɑ"),
        "nan": EnglishIPA(bre: "næn", ame: "næn"),
        "ni": EnglishIPA(bre: "naɪ", ame: "naɪ"),
        "o": EnglishIPA(bre: "əʊ", ame: "oʊ"),
        "open": EnglishIPA(bre: "ˈəʊpən", ame: "ˈoʊpən"),
        "pa": EnglishIPA(bre: "pɑː", ame: "pɑ"),
        "pan": EnglishIPA(bre: "pæn", ame: "pæn"),
        "pans": EnglishIPA(bre: "pænz", ame: "pænz"),
        "pang": EnglishIPA(bre: "pæŋ", ame: "pæŋ"),
        "pen": EnglishIPA(bre: "pɛn", ame: "pɛn"),
        "pens": EnglishIPA(bre: "pɛnz", ame: "pɛnz"),
        "pi": EnglishIPA(bre: "paɪ", ame: "paɪ"),
        "pie": EnglishIPA(bre: "paɪ", ame: "paɪ"),
        "pies": EnglishIPA(bre: "paɪz", ame: "paɪz"),
        "pin": EnglishIPA(bre: "pɪn", ame: "pɪn"),
        "pins": EnglishIPA(bre: "pɪnz", ame: "pɪnz"),
        "ping": EnglishIPA(bre: "pɪŋ", ame: "pɪŋ"),
        "po": EnglishIPA(bre: "pəʊ", ame: "poʊ"),
        "ran": EnglishIPA(bre: "ræn", ame: "ræn"),
        "rang": EnglishIPA(bre: "ræŋ", ame: "ræŋ"),
        "re": EnglishIPA(bre: "riː", ame: "ri"),
        "run": EnglishIPA(bre: "rʌn", ame: "rʌn"),
        "runs": EnglishIPA(bre: "rʌnz", ame: "rʌnz"),
        "sang": EnglishIPA(bre: "sæŋ", ame: "sæŋ"),
        "she": EnglishIPA(bre: "ʃiː", ame: "ʃi"),
        "shun": EnglishIPA(bre: "ʃʌn", ame: "ʃʌn"),
        "song": EnglishIPA(bre: "sɒŋ", ame: "sɔŋ"),
        "songs": EnglishIPA(bre: "sɒŋz", ame: "sɔŋz"),
        "sun": EnglishIPA(bre: "sʌn", ame: "sʌn"),
        "suns": EnglishIPA(bre: "sʌnz", ame: "sʌnz"),
        "ta": EnglishIPA(bre: "tɑː", ame: "tɑ"),
        "tai": EnglishIPA(bre: "taɪ", ame: "taɪ"),
        "tan": EnglishIPA(bre: "tæn", ame: "tæn"),
        "tang": EnglishIPA(bre: "tæŋ", ame: "tæŋ"),
        "ti": EnglishIPA(bre: "tiː", ame: "ti"),
        "tie": EnglishIPA(bre: "taɪ", ame: "taɪ"),
        "ties": EnglishIPA(bre: "taɪz", ame: "taɪz"),
        "tong": EnglishIPA(bre: "tɒŋ", ame: "tɔŋ"),
        "ton": EnglishIPA(bre: "tʌn", ame: "tʌn"),
        "tun": EnglishIPA(bre: "tʌn", ame: "tʌn"),
        "wan": EnglishIPA(bre: "wɒn", ame: "wɑn"),
        "women": EnglishIPA(bre: "ˈwɪmɪn", ame: "ˈwɪmən"),
        "wo": EnglishIPA(bre: "wəʊ", ame: "woʊ"),
        "xi": EnglishIPA(bre: "saɪ", ame: "saɪ"),
        "ya": EnglishIPA(bre: "jɑː", ame: "jɑ"),
        "yang": EnglishIPA(bre: "jæŋ", ame: "jæŋ"),
        "ye": EnglishIPA(bre: "jiː", ame: "ji"),
        "yin": EnglishIPA(bre: "jɪn", ame: "jɪn"),
        "yo": EnglishIPA(bre: "jəʊ", ame: "joʊ"),
        "you": EnglishIPA(bre: "juː", ame: "ju"),
        "zen": EnglishIPA(bre: "zɛn", ame: "zɛn")
    ]
}
