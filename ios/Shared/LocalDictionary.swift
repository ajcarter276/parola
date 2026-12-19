import Foundation

/// Compact on-device EN→IT lexicon used when Apple Translation is unavailable
/// (Simulator) and when the keyboard has no network. Exact phrases win; longer
/// lines fall back to greedy phrase matching so the bar still updates.
enum LocalDictionary {
    static func exact(_ text: String) -> String? {
        let prepared = normalize(text)
        guard !prepared.isEmpty else { return nil }
        if let hit = phrases[prepared] ?? words[prepared] {
            return matchLeadingCase(source: text, translated: hit)
        }
        return nil
    }

    static func translate(_ text: String) -> String? {
        if let hit = exact(text) { return hit }
        let prepared = normalize(text)
        guard !prepared.isEmpty else { return nil }

        let tokens = tokenize(prepared)
        guard !tokens.isEmpty else { return nil }

        var output: [String] = []
        var index = 0
        var known = 0
        while index < tokens.count {
            var matched = false
            let remaining = tokens.count - index
            let maxLen = min(4, remaining)
            if maxLen >= 2 {
                for length in stride(from: maxLen, through: 2, by: -1) {
                    let slice = tokens[index..<(index + length)].joined(separator: " ")
                    if let hit = phrases[slice] {
                        output.append(hit)
                        known += length
                        index += length
                        matched = true
                        break
                    }
                }
            }
            if matched { continue }

            let token = tokens[index]
            if let hit = words[token] ?? phrases[token] {
                output.append(hit)
                known += 1
            } else {
                output.append(token)
            }
            index += 1
        }

        guard known > 0 else { return nil }
        return matchLeadingCase(source: text, translated: output.joined(separator: " "))
    }

    static func normalize(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"[^\p{L}\p{N}'\s]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func matchLeadingCase(source: String, translated: String) -> String {
        guard let first = source.trimmingCharacters(in: .whitespacesAndNewlines).first,
              first.isLetter,
              let translatedFirst = translated.first else {
            return translated
        }
        let head = first.isLowercase ? translatedFirst.lowercased() : translatedFirst.uppercased()
        return head + translated.dropFirst()
    }

    private static func tokenize(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static let phrases: [String: String] = [
        "good morning": "buongiorno",
        "good afternoon": "buon pomeriggio",
        "good evening": "buonasera",
        "good night": "buonanotte",
        "good bye": "arrivederci",
        "see you tomorrow": "ci vediamo domani",
        "see you later": "a dopo",
        "see you soon": "a presto",
        "how are you": "come stai",
        "how are you doing": "come stai",
        "i'm learning italian for my family": "sto imparando l'italiano per la mia famiglia",
        "i am learning italian for my family": "sto imparando l'italiano per la mia famiglia",
        "i'm learning italian": "sto imparando l'italiano",
        "i am learning italian": "sto imparando l'italiano",
        "my family": "la mia famiglia",
        "your family": "la tua famiglia",
        "our family": "la nostra famiglia",
        "thank you": "grazie",
        "thank you very much": "grazie mille",
        "thanks a lot": "grazie mille",
        "you're welcome": "prego",
        "excuse me": "mi scusi",
        "i love you": "ti amo",
        "i miss you": "mi manchi",
        "nice to meet you": "piacere",
        "what is your name": "come ti chiami",
        "what's your name": "come ti chiami",
        "my name is": "mi chiamo",
        "where is": "dov'è",
        "i don't understand": "non capisco",
        "i do not understand": "non capisco",
        "do you speak english": "parli inglese",
        "i speak english": "parlo inglese",
        "i speak italian": "parlo italiano",
        "a little": "un po'",
        "of course": "certo",
        "no problem": "nessun problema",
        "have a nice day": "buona giornata",
        "happy birthday": "buon compleanno",
        "merry christmas": "buon natale",
        "happy new year": "felice anno nuovo",
        "i'm sorry": "mi dispiace",
        "i am sorry": "mi dispiace",
        "let's go": "andiamo",
        "come here": "vieni qui",
        "right now": "adesso",
        "this morning": "stamattina",
        "this evening": "stasera",
        "last night": "ieri sera",
        "next week": "la settimana prossima",
        "every day": "ogni giorno",
        "at home": "a casa",
        "in italy": "in italia",
    ]

    private static let words: [String: String] = [
        "i": "io", "i'm": "sono", "im": "sono", "you": "tu", "you're": "sei",
        "he": "lui", "she": "lei", "we": "noi", "they": "loro", "me": "me",
        "my": "mio", "your": "tuo", "our": "nostro", "his": "suo", "her": "suo",
        "the": "il", "a": "un", "an": "un", "and": "e", "or": "o", "but": "ma",
        "for": "per", "with": "con", "without": "senza", "from": "da", "to": "a",
        "of": "di", "in": "in", "on": "su", "at": "a", "by": "da",
        "is": "è", "are": "sono", "am": "sono", "was": "era", "were": "erano",
        "be": "essere", "been": "stato", "have": "avere", "has": "ha", "had": "aveva",
        "do": "fare", "does": "fa", "did": "ha fatto",
        "can": "potere", "could": "potrebbe", "should": "dovrebbe", "would": "vorrebbe",
        "not": "non", "no": "no", "yes": "sì", "please": "per favore",
        "hello": "ciao", "hi": "ciao", "bye": "ciao", "goodbye": "arrivederci",
        "thanks": "grazie", "thank": "ringraziare",
        "sorry": "scusa", "welcome": "benvenuto",
        "good": "buono", "bad": "cattivo", "great": "ottimo", "nice": "bello",
        "morning": "mattina", "afternoon": "pomeriggio", "evening": "sera", "night": "notte",
        "today": "oggi", "tomorrow": "domani", "yesterday": "ieri", "now": "ora",
        "later": "dopo", "soon": "presto", "always": "sempre", "never": "mai",
        "family": "famiglia", "mother": "madre", "father": "padre", "mom": "mamma",
        "dad": "papà", "sister": "sorella", "brother": "fratello", "son": "figlio",
        "daughter": "figlia", "friend": "amico", "friends": "amici", "child": "bambino",
        "children": "bambini", "people": "gente", "person": "persona", "man": "uomo",
        "woman": "donna",
        "italian": "italiano", "english": "inglese", "italy": "italia", "language": "lingua",
        "learn": "imparare", "learning": "imparando", "speak": "parlare", "speaking": "parlando",
        "say": "dire", "said": "detto", "tell": "dire", "ask": "chiedere",
        "go": "andare", "going": "andando", "come": "venire", "coming": "venendo",
        "see": "vedere", "look": "guardare", "want": "volere", "need": "bisogno",
        "like": "piacere", "love": "amare", "know": "sapere", "think": "pensare",
        "eat": "mangiare", "drink": "bere", "sleep": "dormire",
        "home": "casa", "house": "casa", "school": "scuola", "work": "lavoro",
        "food": "cibo", "water": "acqua", "coffee": "caffè", "wine": "vino",
        "bread": "pane", "cheese": "formaggio",
        "time": "tempo", "day": "giorno", "week": "settimana", "month": "mese",
        "year": "anno", "hour": "ora", "minute": "minuto",
        "where": "dove", "when": "quando", "why": "perché", "what": "cosa",
        "who": "chi", "how": "come", "which": "quale",
        "this": "questo", "that": "quello", "these": "questi", "those": "quelli",
        "here": "qui", "there": "là", "very": "molto", "more": "più", "less": "meno",
        "big": "grande", "small": "piccolo", "new": "nuovo", "old": "vecchio",
        "happy": "felice", "sad": "triste", "tired": "stanco", "hungry": "affamato",
        "help": "aiuto", "stop": "fermati", "wait": "aspetta",
        "one": "uno", "two": "due", "three": "tre", "four": "quattro", "five": "cinque",
        "six": "sei", "seven": "sette", "eight": "otto", "nine": "nove", "ten": "dieci",
        "red": "rosso", "blue": "blu", "green": "verde", "white": "bianco", "black": "nero",
        "book": "libro", "phone": "telefono", "car": "macchina", "train": "treno",
        "city": "città", "street": "strada",
        "sun": "sole", "rain": "pioggia", "hot": "caldo", "cold": "freddo",
        "beautiful": "bello", "because": "perché", "if": "se", "then": "allora",
        "also": "anche", "only": "solo", "again": "ancora", "still": "ancora",
        "already": "già", "maybe": "forse", "really": "davvero", "too": "troppo",
        "about": "su", "after": "dopo", "before": "prima", "between": "tra",
        "under": "sotto", "over": "sopra", "near": "vicino",
        "all": "tutto", "some": "alcuni", "any": "qualsiasi", "every": "ogni",
        "much": "molto", "many": "molti", "few": "pochi",
        "first": "primo", "last": "ultimo", "next": "prossimo",
        "monday": "lunedì", "tuesday": "martedì", "wednesday": "mercoledì",
        "thursday": "giovedì", "friday": "venerdì", "saturday": "sabato", "sunday": "domenica",
    ]
}
