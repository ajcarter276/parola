import Combine
import Foundation
import UIKit

enum KeyboardPage {
    case letters
    case numbers
    case symbols
}

enum ShiftState {
    case off
    case on
    case locked
}

@MainActor
final class KeyboardModel: ObservableObject {
    weak var controller: KeyboardViewController?

    @Published var page: KeyboardPage = .letters
    @Published var shift: ShiftState = .on
    @Published var needsGlobe = true
    @Published var hasFullAccess = false

    @Published var sourceSentence = ""
    @Published var translatedQuery = ""
    @Published var italianSentence = ""
    @Published var italianWord = ""
    @Published var italianPhrase = ""
    @Published var wordSource = ""
    @Published var phraseSource = ""
    @Published var status = ""
    @Published var isEcho = true
    @Published var isTranslating = false

    private var generation = 0
    private var translateTask: Task<Void, Never>?
    private var lastSpaceAt: Date?
    private var lastShiftTap: Date?

    var barText: String {
        if !sourceSentence.isEmpty, !italianSentence.isEmpty, !isEcho {
            return italianSentence
        }
        if !sourceSentence.isEmpty {
            return sourceSentence
        }
        return "Italian shows up here"
    }

    var canInsertSentence: Bool {
        !italianSentence.isEmpty && !isEcho && !sourceSentence.isEmpty
    }

    func refreshFromDocument() {
        guard let controller else { return }
        let before = controller.documentBefore
        let after = controller.documentAfter
        let combined = before + after
        let caret = before.count
        let segment = Segmenter.segment(combined, cursor: caret)
        sourceSentence = segment.sentence
        wordSource = Segmenter.distinctWord(in: segment) ?? ""
        phraseSource = segment.phrase ?? segment.pausedPhrase ?? ""

        if sourceSentence.isEmpty {
            italianSentence = ""
            translatedQuery = ""
            italianWord = ""
            italianPhrase = ""
            isEcho = true
            status = hasFullAccess ? "" : accessHint
            isTranslating = false
            translateTask?.cancel()
            applyAutocapitalization(before: before)
            return
        }

        if translatedQuery == sourceSentence, !italianSentence.isEmpty,
           LocalDictionary.normalize(italianSentence) != LocalDictionary.normalize(sourceSentence) {
            isEcho = false
        } else {
            isEcho = true
            if translatedQuery != sourceSentence {
                italianSentence = ""
                translatedQuery = ""
            }
        }

        applyAutocapitalization(before: before)
        scheduleTranslation(reason: Segmenter.inputReason(before), segment: segment)
    }

    func tapLetter(_ letter: String) {
        let value = shift == .off ? letter.lowercased() : letter.uppercased()
        controller?.insert(value)
        if shift == .on { shift = .off }
        lastSpaceAt = nil
    }

    func tapShift() {
        let now = Date()
        if let last = lastShiftTap, now.timeIntervalSince(last) < 0.35 {
            shift = .locked
        } else if shift == .off {
            shift = .on
        } else {
            shift = .off
        }
        lastShiftTap = now
    }

    func tapBackspace() {
        controller?.deleteBackward()
        lastSpaceAt = nil
    }

    func tapSpace() {
        let now = Date()
        if let last = lastSpaceAt, now.timeIntervalSince(last) < 0.35 {
            controller?.deleteBackward()
            controller?.insert(". ")
            shift = .on
        } else {
            controller?.insert(" ")
        }
        lastSpaceAt = now
    }

    func tapReturn() {
        controller?.insert("\n")
        shift = .on
        lastSpaceAt = nil
    }

    func tapPunctuation(_ value: String) {
        controller?.insert(value)
        if ".!?".contains(value) {
            shift = .on
        }
        lastSpaceAt = nil
    }

    func insertTranslation() {
        guard canInsertSentence else { return }
        controller?.replaceSuffix(sourceSentence, with: italianSentence)
    }

    func insertWord() {
        guard !italianWord.isEmpty, !wordSource.isEmpty else { return }
        controller?.replaceSuffix(wordSource, with: italianWord)
    }

    func insertPhrase() {
        guard !italianPhrase.isEmpty, !phraseSource.isEmpty else { return }
        controller?.replaceSuffix(phraseSource, with: italianPhrase)
    }

    func advanceKeyboard() {
        controller?.advanceKeyboard()
    }

    private var accessHint: String {
        "Turn on Full Access for live translation in Simulator"
    }

    private func applyAutocapitalization(before: String) {
        guard shift != .locked else { return }
        let type = controller?.autocapitalization ?? .sentences
        switch type {
        case .none:
            if shift == .on { shift = .off }
        case .allCharacters:
            shift = .locked
        case .words:
            if before.isEmpty || before.last?.isWhitespace == true { shift = .on }
        default:
            if before.isEmpty || before.range(of: #"[.!?]\s*$"#, options: .regularExpression) != nil || before.hasSuffix("\n") {
                shift = .on
            }
        }
    }

    private func scheduleTranslation(reason: InputReason, segment: Segment) {
        generation += 1
        let scheduled = generation
        translateTask?.cancel()
        let delay = Segmenter.delayNanoseconds[reason] ?? 520_000_000
        isTranslating = true
        if italianSentence.isEmpty {
            status = "Translating…"
        }

        translateTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else { return }
            await self?.runTranslation(generation: scheduled, reason: reason, segment: segment)
        }
    }

    private func runTranslation(generation scheduled: Int, reason: InputReason, segment: Segment) async {
        guard scheduled == generation else { return }
        let jobs = Segmenter.jobs(for: segment, reason: reason)
        guard !jobs.isEmpty else {
            isTranslating = false
            status = ""
            return
        }

        let allowNetwork = hasFullAccess
        var sentenceResult: TranslationResult?
        var wordResult: TranslationResult?
        var phraseResult: TranslationResult?

        for job in jobs {
            if Task.isCancelled || scheduled != generation { return }
            do {
                let result = try await Translator.shared.translate(job.text, allowNetwork: allowNetwork)
                try? await Task.sleep(nanoseconds: 80_000_000)
                switch job.kind {
                case .sentence: sentenceResult = result
                case .word: wordResult = result
                case .phrase: phraseResult = result
                }
            } catch {
                continue
            }
        }

        guard scheduled == generation else { return }

        if let sentenceResult {
            italianSentence = sentenceResult.text
            translatedQuery = segment.sentence
            isEcho = false
            status = statusLine(for: sentenceResult)
        } else if !allowNetwork {
            status = accessHint
            isEcho = true
        } else {
            status = "Couldn't translate that line"
        }

        if let wordResult {
            italianWord = wordResult.text
        } else {
            italianWord = ""
        }
        if let phraseResult {
            italianPhrase = phraseResult.text
        } else {
            italianPhrase = ""
        }
        isTranslating = false
    }

    private func statusLine(for result: TranslationResult) -> String {
        switch result.provider {
        case .cache:
            return "Already translated"
        case .apple:
            return "On this iPhone"
        case .network:
            return hasFullAccess ? "Network translator" : ""
        case .local:
            return hasFullAccess ? "On-device dictionary" : "Dictionary · Full Access off"
        }
    }
}
