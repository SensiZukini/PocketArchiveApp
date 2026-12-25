import Foundation

/// What was typed into a search field, ready to be looked for in names. Every word has to be there, in any order;
/// capitals, accents and apostrophes don't matter.
struct Typed {
    let words: [String]
    init(_ text: String) { words = text.searchWords.map(\.plain).filter { !$0.isEmpty } }
    var isEmpty: Bool { words.isEmpty }
    /// Whether each word stands in one of these names. True as long as nothing was typed.
    func fits(_ names: [String]) -> Bool {
        guard !words.isEmpty else { return true }
        let names = names.map(\.plain)
        return words.allSatisfy { w in names.contains { Self.stands(w, in: $0) } }
    }
    /// A number counts from its first digit on: “6” is not in “2006”, but “20” is.
    private static func stands(_ word: String, in name: String) -> Bool {
        guard let first = word.first, first.isASCII, first.isNumber else { return name.contains(word) }
        var from = name.startIndex
        while let r = name.range(of: word, range: from..<name.endIndex) {
            if r.lowerBound == name.startIndex || !("0"..."9").contains(name[name.index(before: r.lowerBound)]) { return true }
            from = name.index(after: r.lowerBound)
        }
        return false
    }
    func fits(_ names: String...) -> Bool { fits(names) }
    var text: String { words.joined(separator: " ") }
}

extension String {
    /// The words of a search. What only joins them doesn't count: “Sword & Shield, Charizard” has three.
    var searchWords: [String] {
        let words = split { $0.isWhitespace || $0 == "," || $0 == "&" || $0 == "＆" }.filter { !$0.allSatisfy { "-–—/·•+".contains($0) } }
        return (words.isEmpty ? split(whereSeparator: \.isWhitespace) : words).map(String.init)
    }

    /// Without capitals, accents and apostrophes: “Farfetch’d” and “farfetchd” are the same, “Flabébé” and “flabebe” too.
    var plain: String {
        let low = lowercased()
        guard low.unicodeScalars.contains(where: { !$0.isASCII || $0 == "'" || $0 == "`" }) else { return low }
        var out = String.UnicodeScalarView()
        for s in low.decomposedStringWithCanonicalMapping.unicodeScalars {
            switch s.value {
            case 0x300...0x36F, 0x27, 0x60, 0xB4, 0x2BC, 0x2018, 0x2019: continue
            case 0xFF01...0xFF5E: out.append(Unicode.Scalar(s.value - 0xFEE0)!)   // the wide letters and digits of Japanese names
            default: out.append(s)
            }
        }
        return String(out).precomposedStringWithCanonicalMapping
    }

    /// The ways the catalog may write a typed word, this one first: “flabebe” is “flabébé” there, “farfetchd” “farfetch'd” or “farfetch’d”
    /// (an iPhone's keyboard types the second), “charizard-ex” is “charizard ex” on newer cards.
    var spellings: [String] {
        let typed = lowercased()
        var bare = String.UnicodeScalarView()
        for s in typed.decomposedStringWithCanonicalMapping.unicodeScalars where !(0x300...0x36F).contains(s.value) {
            bare.append([0x60, 0xB4, 0x2BC, 0x2018, 0x2019].contains(s.value) ? "'" : s)
        }
        var all = [String(bare).precomposedStringWithCanonicalMapping]
        func also(_ more: (String) -> [String]) { all += all.flatMap(more) }
        also { $0.count > 1 && $0.hasPrefix("#") ? [String($0.dropFirst())] : [] }
        also { $0.contains("-") ? [$0.replacingOccurrences(of: "-", with: " ")] : [] }
        also { w in
            if w.contains("'") { return [w.replacingOccurrences(of: "'", with: "’")] }
            guard w.count > 1, let end = w.last, end == "s" || end == "d" else { return [] }
            return ["'", "’"].map { "\(w.dropLast())\($0)\(end)" }
        }
        also { w in
            guard let e = w.firstIndex(of: "e") else { return [] }
            return [w.replacingCharacters(in: e...e, with: "é"), w.replacingOccurrences(of: "e", with: "é")]
        }
        var seen = Set<String>()
        return ([typed] + all).filter { seen.insert($0).inserted }
    }

    /// The ways a card's number may be printed: “6” is “006” on newer cards and “No. 006” on the oldest Japanese ones. Empty if this is no number.
    var cardNumbers: [String] {
        let w = hasPrefix("#") ? dropFirst() : self[...]
        let digits = w.prefix { $0.isASCII && $0.isNumber }, rest = w.dropFirst(digits.count)
        guard (1...3).contains(digits.count), rest.count < 2 || rest.first == "/" else { return [] }
        let bare = digits.drop { $0 == "0" }
        guard !bare.isEmpty else { return [] }
        return (0...2).map { String(repeating: "0", count: $0) + bare + rest } + ["No. " + String(repeating: "0", count: 3 - bare.count) + bare + rest]
    }
}

extension CatalogStore {
    /// Cards by English or Japanese name, number, set or set code, in any mixture: “pikachu 151”, “charizard 4/102”, “OBF 125”.
    /// As many cards as one search shows, and all that most of them find: there are 839 cards with Pikachu in the name.
    static let mostFound = 2000

    /// Every word must fit. First what has exactly this number or name, then names with these words in them (Mew ex, Shining Mew), then names
    /// that begin with them or hold them (Mewtwo), then the rest, each by release.
    func search(_ raw: String, scope: LanguageScope, limit: Int = CatalogStore.mostFound) -> [Card] {
        let words = raw.searchWords.map { $0.lowercased() }
        guard !words.isEmpty else { return [] }
        let known = words.map(written), byName = having(words, known, scope), best = order(words, known)
        let named = read("\(byName.cards) ORDER BY \(best.terms), c.released_sort, c.sort LIMIT ?", byName.values + best.values + [.int(limit)])
        let coded = byCode(words, known, scope, nothingElse: named.isEmpty).flatMap { read("\($0.cards) ORDER BY c.released_sort, c.sort LIMIT ?", $0.values + [.int(limit)]) }
        var seen = Set<String>()
        // A code with its number means that card. In “charizard ex 6” it is rather a name, though Expedition's code is EX.
        return Array((words.filter { !Self.printedLanguages.contains($0) }.count == 2 ? coded + named : named + coded).filter { seen.insert($0.id).inserted }.prefix(limit))
    }

    /// What stands first among the cards that fit.
    private func order(_ words: [String], _ known: [[String]]) -> (terms: String, values: [SQLiteDB.Value]) {
        var terms: [String] = [], values: [SQLiteDB.Value] = []
        func first(_ test: String, _ v: [String]) { terms.append("(\(test)) DESC"); values += Self.texts(v) }
        func like(_ columns: [String], _ patterns: [String]) {
            first(columns.flatMap { c in patterns.map { _ in "\(c) LIKE ?" } }.joined(separator: " OR "), columns.flatMap { _ in patterns })
        }
        let text = words.joined(separator: " "), numbers = text.cardNumbers.isEmpty ? [text] : text.cardNumbers
        first("c.number_short IN (\(Self.marks(numbers))) OR c.number IN (\(Self.marks(numbers)))", numbers + numbers)

        // What was typed without its numbers, in every spelling the catalog has. “charizard ex” is also Charizard-EX there, “ピカチュウ ex” ピカチュウEX.
        var told = zip(words, known).filter { $0.0.cardNumbers.isEmpty }.map(\.1)
        if told.isEmpty { told = known }
        var names = [""]
        for spelled in told { names = Array(names.flatMap { n in spelled.map { "\(n) \($0.replacingOccurrences(of: "-", with: " "))" } }.prefix(8)) }
        names = Array(Set(names)).sorted()
        let close = names.map { $0.filter { $0 != " " } }, columns = ["c.name", "c.english_name"]
        let loose = columns.map { "' '||replace(\($0),'-',' ')||' '" }, tight = columns.map { "replace(replace(\($0),'-',''),' ','')" }
        first(tight.map { "\($0) COLLATE NOCASE IN (\(Self.marks(close)))" }.joined(separator: " OR "), close + close)
        like(loose, names.map { "%\($0) %" }); like(tight, close.map { "\($0)%" }); like(tight, close.map { "%\($0)%" })

        let printed = words.filter { $0.count < 3 }.flatMap { $0.cardNumbers.dropLast() }
        if !printed.isEmpty { first("c.number_short IN (\(Self.marks(printed)))", printed) }   // “4” is rather 4/102 than No. 004
        return (terms.joined(separator: ", "), values)
    }

    /// The same cards in no order, to pick them out of others.
    func matching(_ raw: String, scope: LanguageScope) -> Set<String> {
        let words = raw.searchWords.map { $0.lowercased() }
        guard !words.isEmpty else { return [] }
        func ids(_ h: Having) -> [String] { (try? db.query("SELECT c.id FROM \(h.cards)", h.values) { $0.text(0) }) ?? [] }
        let known = words.map(written), found = Set(ids(having(words, known, scope)))
        return byCode(words, known, scope, nothingElse: found.isEmpty).reduce(into: found) { $0.formUnion(ids($1)) }
    }

    private typealias Having = (cards: String, values: [SQLiteDB.Value])

    /// The cards every word fits. With a code, that word is the set they are in, and numbers are theirs alone.
    private func having(_ words: [String], _ known: [[String]], _ scope: LanguageScope, code: String? = nil) -> Having {
        var fits = ["s.language IN (\(scope.languages.map { "'\($0.rawValue)'" }.joined(separator: ",")))"], values: [SQLiteDB.Value] = [], index: [String] = []
        for (w, spelled) in zip(words, known) {
            let numbers = w.cardNumbers
            if code != nil, Self.printedLanguages.contains(w) { continue }
            if w == code {
                let sets = setWords.codes[w] ?? []
                fits.append("c.set_id IN (\(Self.marks(sets)))"); values += Self.texts(sets)
            } else if code != nil, !numbers.isEmpty {
                fits.append("(c.number_short IN (\(Self.marks(numbers))) OR c.number IN (\(Self.marks(numbers))))"); values += Self.texts(numbers + numbers)
            } else if w.count >= 3 {
                // The index knows names, numbers and sets, by groups of three letters.
                index.append("(" + spelled.map(Self.quoted).joined(separator: " OR ") + ")")
            } else {
                // Shorter words are looked up in names, as numbers, and as words of a set's name: XY, GO.
                let number = numbers.isEmpty ? [w] : numbers, sets = setWords.names[w] ?? []
                var ways = spelled.map { _ in "c.name LIKE ? OR c.english_name LIKE ?" }
                ways.append("c.number_short IN (\(Self.marks(number)))")
                if !sets.isEmpty { ways.append("c.set_id IN (\(Self.marks(sets)))") }
                fits.append("(\(ways.joined(separator: " OR ")))")
                values += Self.texts(spelled.flatMap { ["%\($0)%", "%\($0)%"] } + number + sets)
            }
        }
        if !index.isEmpty { fits.append("card_search MATCH ?"); values.append(.text(index.joined(separator: " AND "))) }
        return ("\(index.isEmpty ? "cards c" : "card_search f JOIN cards c ON c.id=f.card_id") JOIN sets s ON s.id=c.set_id WHERE \(fits.joined(separator: " AND "))", values)
    }

    /// What stands small beside the set code: “OBF EN 125/197”.
    private static let printedLanguages: Set<String> = ["en", "jp"]
    /// Newer cards carry a set code and a number in their corner. A code is read as one when there is a number too, or when nothing goes by that name.
    private func byCode(_ words: [String], _ known: [[String]], _ scope: LanguageScope, nothingElse: Bool) -> [Having] {
        guard nothingElse || (words.count > 1 && words.contains { !$0.cardNumbers.isEmpty }) else { return [] }
        return words.filter { setWords.codes[$0] != nil }.map { having(words, known, scope, code: $0) }
    }

    /// Those spellings that are in the index; the word as it was typed if none is, or if it is too short for it.
    private func written(_ word: String) -> [String] {
        let known = word.spellings.filter { s in
            s.count >= 3 && (try? db.query("SELECT 1 FROM card_search WHERE card_search MATCH ? LIMIT 1", [.text(Self.quoted(s))]) { _ in true })?.isEmpty == false
        }
        return word.count < 3 ? [word] + known : known.isEmpty ? [word] : known
    }

    /// Sets by their code, and by the words of one or two letters in their names.
    private var setWords: (codes: [String: [String]], names: [String: [String]]) {
        once("set words") {
            var codes: [String: [String]] = [:], names: [String: [String]] = [:]
            for (id, name, code) in (try? db.query("SELECT id, english_name, code FROM sets", map: { ($0.text(0), $0.text(1), $0.text(2)) })) ?? [] {
                if !code.isEmpty { codes[code.lowercased(), default: []].append(id) }
                for w in Set(name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)) where w.count < 3 { names[w, default: []].append(id) }
            }
            return (codes, names)
        }
    }

    private static func texts(_ all: [String]) -> [SQLiteDB.Value] { all.map { .text($0) } }
    private static func marks(_ all: [String]) -> String { Array(repeating: "?", count: all.count).joined(separator: ",") }
    private static func quoted(_ word: String) -> String { "\"" + word.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
}
