import Foundation

/// What the suggestion bar should translate, given the text and caret.
/// Sentence boundaries match the web prototype: `.` `!` `?` and newlines,
/// with a short abbreviation list so "Mr. Smith" stays one sentence.
enum InputReason: String {
    case idle
    case boundary
    case sentence
}

struct Segment: Equatable {
    var sentence: String
    var word: String?
    var phrase: String?
    var pausedPhrase: String?
    var wordComplete: Bool
    var sentenceComplete: Bool

    static let empty = Segment(
        sentence: "",
        word: nil,
        phrase: nil,
        pausedPhrase: nil,
        wordComplete: false,
        sentenceComplete: false
    )
}

struct TranslationJob: Equatable {
    enum Kind: String {
        case sentence
        case word
        case phrase
    }

    var kind: Kind
    var text: String
}

enum Segmenter {
    static let delayNanoseconds: [InputReason: UInt64] = [
        .idle: 520_000_000,
        .boundary: 160_000_000,
        .sentence: 100_000_000,
    ]

    private static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "sr", "jr", "st",
        "eg", "ie", "sig", "ecc", "vs", "etc",
    ]

    private static let weakStart: Set<String> = ["you", "a", "an", "the", "to", "of", "for"]

    static func segment(_ text: String, cursor: Int? = nil) -> Segment {
        let source = text
        let end = max(0, min(cursor ?? source.count, source.count))
        let upto = String(source.prefix(end))
        let parts = splitChunks(upto)
        if parts.isEmpty { return .empty }

        var current = parts[parts.count - 1]
        var usedPrevious = false
        if current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, parts.count >= 2 {
            current = parts[parts.count - 2]
            usedPrevious = true
        }
        if current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .empty }

        let sentence = collapseSpaces(current.trimmingCharacters(in: .whitespacesAndNewlines))
        let sentenceComplete = usedPrevious || current.range(of: #"[.!?]\s*$"#, options: .regularExpression) != nil
        let core = sentence.replacingOccurrences(of: #"[.!?]+$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let words = core.isEmpty ? [] : core.split(whereSeparator: \.isWhitespace).map(String.init)
        let word = words.last
        let wordComplete = word != nil && (usedPrevious || current.range(of: #"[\s.!?]$"#, options: .regularExpression) != nil)
        let pausedPhrase = pickPhrase(words: words, core: core)

        return Segment(
            sentence: sentence,
            word: word,
            phrase: wordComplete ? pausedPhrase : nil,
            pausedPhrase: pausedPhrase,
            wordComplete: wordComplete,
            sentenceComplete: sentenceComplete
        )
    }

    static func inputReason(_ beforeCursor: String) -> InputReason {
        if beforeCursor.range(of: #"[.!?\n]\s*$"#, options: .regularExpression) != nil {
            return .sentence
        }
        if beforeCursor.range(of: #"\s$"#, options: .regularExpression) != nil {
            return .boundary
        }
        return .idle
    }

    static func jobs(for seg: Segment, reason: InputReason) -> [TranslationJob] {
        var jobs: [TranslationJob] = []
        let sentence = seg.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        let core = sentence.replacingOccurrences(of: #"[.!?…]+$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if isTranslatable(sentence) {
            jobs.append(TranslationJob(kind: .sentence, text: sentence))
        }

        let partialOk = reason == .idle
        let word = seg.word ?? ""
        if !word.isEmpty,
           (seg.wordComplete || partialOk),
           isTranslatable(word),
           word.lowercased() != core.lowercased() {
            jobs.append(TranslationJob(kind: .word, text: word))
        }

        let phrase = (reason == .idle ? seg.pausedPhrase : seg.phrase) ?? ""
        if !phrase.isEmpty, isTranslatable(phrase), phrase.lowercased() != core.lowercased() {
            jobs.append(TranslationJob(kind: .phrase, text: phrase))
        }

        var seen = Set<String>()
        return jobs.filter { job in
            let key = job.text.lowercased()
            if seen.contains(key) { return false }
            seen.insert(key)
            return true
        }
    }

    static func isTranslatable(_ text: String) -> Bool {
        text.rangeOfCharacter(from: .letters) != nil
    }

    static func distinctWord(in seg: Segment) -> String? {
        guard let word = seg.word, !word.isEmpty else { return nil }
        let core = seg.sentence.replacingOccurrences(of: #"[.!?…]+$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if word.lowercased() == core.lowercased() { return nil }
        return word
    }

    private static func pickPhrase(words: [String], core: String) -> String? {
        if words.count < 2 { return nil }
        var chosen = Array(words.suffix(2))
        if weakStart.contains(chosen[0].lowercased()), words.count >= 3 {
            let trigram = Array(words.suffix(3))
            if trigram.joined(separator: " ").count <= 36 {
                chosen = trigram
            }
        }
        let phrase = chosen.joined(separator: " ")
        if phrase.count > 36 { return nil }
        if phrase.lowercased() == core.lowercased() { return nil }
        let sentenceWords = core.isEmpty ? 0 : core.split(whereSeparator: \.isWhitespace).count
        if sentenceWords <= 4 && phrase.split(whereSeparator: \.isWhitespace).count >= sentenceWords - 1 {
            return nil
        }
        return phrase
    }

    private static func splitChunks(_ upto: String) -> [String] {
        var parts: [String] = []
        let chars = Array(upto)
        var start = 0
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "\n" {
                parts.append(String(chars[start...i]))
                start = i + 1
                i += 1
                continue
            }
            if ch != "." && ch != "!" && ch != "?" {
                i += 1
                continue
            }
            if ch == "." && isAbbreviationDot(before: String(chars[start..<i]), rest: String(chars[i...])) {
                i += 1
                continue
            }
            var j = i + 1
            while j < chars.count && ".!?".contains(chars[j]) { j += 1 }
            parts.append(String(chars[start..<j]))
            start = j
            i = j
        }
        if start < chars.count {
            parts.append(String(chars[start...]))
        }
        return parts
    }

    private static func isAbbreviationDot(before: String, rest: String) -> Bool {
        if before.range(of: #"(?:^|\s)e$"#, options: [.regularExpression, .caseInsensitive]) != nil,
           rest.range(of: #"^\.g\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return true
        }
        if before.range(of: #"(?:^|\s)i$"#, options: [.regularExpression, .caseInsensitive]) != nil,
           rest.range(of: #"^\.e\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return true
        }
        let token = (before.split(whereSeparator: \.isWhitespace).last.map(String.init) ?? "")
            .replacingOccurrences(of: ".", with: "")
            .lowercased()
        return abbreviations.contains(token)
    }

    private static func collapseSpaces(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }
}
