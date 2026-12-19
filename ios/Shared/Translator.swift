import Foundation
#if canImport(Translation)
import Translation
#endif

enum TranslationProvider: String {
    case cache
    case apple
    case network
    case local
}

struct TranslationResult: Equatable {
    var text: String
    var provider: TranslationProvider
    var cached: Bool
}

enum TranslationFailure: Error {
    case empty
    case unavailable
}

/// Layered EN→IT translator sized for a keyboard extension.
///
/// 1. Apple `TranslationSession(installedSource:target:)` when the on-device
///    models are installed. This is the path for a physical iPhone: no Full
///    Access, words stay on the device. It does **not** run in the Simulator.
/// 2. A no-key network translator when Full Access is on. Needed so this proof
///    of concept can translate arbitrary English in the Simulator today.
/// 3. A compact local dictionary so the bar still moves with Full Access off
///    and with no network.
actor Translator {
    static let shared = Translator()

    private var cache: [String: TranslationResult] = [:]
    private var cacheOrder: [String] = []
    private let maxCache = 200
    private var appleUnavailable = false

    func peek(_ text: String) -> TranslationResult? {
        cache[cacheKey(text)]
    }

    func translate(_ text: String, allowNetwork: Bool) async throws -> TranslationResult {
        let query = collapse(text)
        guard Segmenter.isTranslatable(query) else { throw TranslationFailure.empty }

        let key = cacheKey(query)
        if let hit = cache[key] {
            return TranslationResult(text: hit.text, provider: .cache, cached: true)
        }

        #if !targetEnvironment(simulator)
        if let apple = await translateWithApple(query) {
            return remember(key, apple, provider: .apple)
        }
        #endif

        if let exact = LocalDictionary.exact(query) {
            return remember(key, exact, provider: .local)
        }

        if allowNetwork, let networked = await translateWithNetwork(query) {
            return remember(key, networked, provider: .network)
        }

        if let local = LocalDictionary.translate(query) {
            return remember(key, local, provider: .local)
        }

        throw TranslationFailure.unavailable
    }

    private func remember(_ key: String, _ text: String, provider: TranslationProvider) -> TranslationResult {
        let result = TranslationResult(text: text, provider: provider, cached: false)
        if cache[key] == nil {
            cacheOrder.append(key)
        }
        cache[key] = result
        while cacheOrder.count > maxCache {
            let oldest = cacheOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
        return result
    }

    private func cacheKey(_ text: String) -> String {
        "en|it|\(collapse(text).lowercased())"
    }

    private func collapse(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func translateWithApple(_ text: String) async -> String? {
        if appleUnavailable { return nil }
        #if canImport(Translation)
        if #available(iOS 26.0, *) {
            do {
                let session = makeAppleSession()
                let response = try await session.translate(text)
                let translated = response.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !translated.isEmpty, !sameMeaning(translated, text) else { return nil }
                return LocalDictionary.matchLeadingCase(source: text, translated: translated)
            } catch {
                appleUnavailable = true
                return nil
            }
        }
        #endif
        appleUnavailable = true
        return nil
    }

    #if canImport(Translation)
    @available(iOS 26.0, *)
    private func makeAppleSession() -> TranslationSession {
        let source = Locale.Language(identifier: "en")
        let target = Locale.Language(identifier: "it")
        if #available(iOS 26.4, *) {
            return TranslationSession(installedSource: source, target: target, preferredStrategy: .lowLatency)
        }
        return TranslationSession(installedSource: source, target: target)
    }
    #endif

    private func translateWithNetwork(_ text: String) async -> String? {
        if let google = await googleTranslate(text) { return google }
        if let chrome = await googleChromeTranslate(text) { return chrome }
        if let memory = await myMemoryTranslate(text) { return memory }
        return nil
    }

    private func googleTranslate(_ text: String) async -> String? {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
        components?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "en"),
            URLQueryItem(name: "tl", value: "it"),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text),
        ]
        guard let url = components?.url else { return nil }
        do {
            let (data, response) = try await fetch(url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            let parsed = try JSONSerialization.jsonObject(with: data)
            guard let root = parsed as? [Any], let parts = root.first as? [Any] else { return nil }
            let joined = parts.compactMap { part -> String? in
                guard let row = part as? [Any], let piece = row.first as? String else { return nil }
                return piece
            }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !joined.isEmpty, !sameMeaning(joined, text) else { return nil }
            return LocalDictionary.matchLeadingCase(source: text, translated: decodeEntities(joined))
        } catch {
            return nil
        }
    }

    private func googleChromeTranslate(_ text: String) async -> String? {
        var components = URLComponents(string: "https://clients5.google.com/translate_a/t")
        components?.queryItems = [
            URLQueryItem(name: "client", value: "dict-chrome-ex"),
            URLQueryItem(name: "sl", value: "en"),
            URLQueryItem(name: "tl", value: "it"),
            URLQueryItem(name: "q", value: text),
        ]
        guard let url = components?.url else { return nil }
        do {
            let (data, response) = try await fetch(url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            let parsed = try JSONSerialization.jsonObject(with: data)
            let joined: String
            if let array = parsed as? [String] {
                joined = array.joined()
            } else if let array = parsed as? [Any], let first = array.first as? String {
                joined = first
            } else {
                return nil
            }
            let trimmed = joined.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !sameMeaning(trimmed, text) else { return nil }
            return LocalDictionary.matchLeadingCase(source: text, translated: decodeEntities(trimmed))
        } catch {
            return nil
        }
    }

    private func myMemoryTranslate(_ text: String) async -> String? {
        var components = URLComponents(string: "https://api.mymemory.translated.net/get")
        components?.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "langpair", value: "en|it"),
        ]
        guard let url = components?.url else { return nil }
        do {
            let (data, response) = try await fetch(url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let status = json["responseStatus"] as? Int ?? 0
            let translated = decodeEntities((json["responseData"] as? [String: Any])?["translatedText"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if status == 429 || translated.uppercased().contains("MYMEMORY WARNING") {
                return nil
            }
            guard !translated.isEmpty, !sameMeaning(translated, text) else { return nil }
            return LocalDictionary.matchLeadingCase(source: text, translated: translated)
        } catch {
            return nil
        }
    }

    private func fetch(_ url: URL) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", forHTTPHeaderField: "User-Agent")
        return try await URLSession.shared.data(for: request)
    }

    private func sameMeaning(_ a: String, _ b: String) -> Bool {
        normalizeMeaning(a) == normalizeMeaning(b) && !normalizeMeaning(a).isEmpty
    }

    private func normalizeMeaning(_ value: String) -> String {
        value.lowercased()
            .replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func decodeEntities(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}
