import Foundation

/// One line of a collection exported from the Collectr app.
struct CollectrRow: Identifiable, Hashable {
    /// Its place in the file.
    let id: Int
    var portfolio = "", set = "", name = "", number = "", variance = "", grade = "", condition = "", notes = ""
    var category = "Pokemon"
    var paid: Double?, ownPrice: Double?
    var quantity = 1
    var watched = false
    var added: DateComponents?

    var isPokemon: Bool { category.plain.contains("pokemon") }
    /// Something you watch there without having it.
    var isWatched: Bool { watched || quantity == 0 }
    /// In Collectr a wishlist is a portfolio like any other. Only its name tells.
    static func namesWishes(_ portfolio: String) -> Bool {
        let n = portfolio.plain.filter(\.isLetter)
        return ["wishlist", "wantlist", "wishes", "wants", "wanted", "watchlist"].contains { n.contains($0) }
    }
    /// "Reverse Holofoil · Near Mint · 2×"
    var detail: String {
        [variance, grade.isEmpty || grade.plain == "ungraded" ? condition : grade, quantity > 1 ? "\(quantity)×" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    var conditionHere: CardCondition {
        switch condition.plain {
        case let c where c.hasPrefix("light"): .lp
        case let c where c.hasPrefix("moderate"): .mp
        case let c where c.hasPrefix("heav"): .hp
        case let c where c.hasPrefix("damage"): .damaged
        default: .nm
        }
    }
    /// "PSA 2.0 GOOD" is PSA and 2.
    var graded: (company: String, grade: String)? {
        let words = grade.split(separator: " ").map(String.init)
        guard grade.plain != "ungraded", let i = words.firstIndex(where: { Double($0) != nil }), i > 0, let n = Double(words[i]) else { return nil }
        return (words[..<i].joined(separator: " "), n == n.rounded() ? "\(Int(n))" : "\(n)")
    }
}

/// The file Collectr makes under Export: a table with one line for each product.
enum CollectrFile {
    enum Problem: LocalizedError {
        case notCollectr, empty
        var errorDescription: String? {
            switch self {
            case .notCollectr: "This isn't a collection exported from Collectr. It should be a .csv file with a “Product Name” column."
            case .empty: "There are no cards in this file."
            }
        }
    }

    static func rows(_ data: Data) throws -> [CollectrRow] {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else { throw Problem.notCollectr }
        let table = cells(text)
        guard let head = table.first?.map({ $0.plain.trimmingCharacters(in: .whitespaces) }), let name = head.firstIndex(of: "product name") else { throw Problem.notCollectr }
        func column(_ title: String) -> Int? { head.firstIndex { $0.hasPrefix(title) } }
        let at = (portfolio: column("portfolio"), category: column("category"), set: head.firstIndex(of: "set"), number: column("card number"), variance: column("varian"),
                  grade: column("grade"), condition: column("card condition"), paid: column("average cost"), quantity: column("quantity"), own: column("price override"),
                  watch: column("watchlist"), added: column("date added"), notes: column("notes"))
        let rows: [CollectrRow] = table.dropFirst().enumerated().compactMap { i, line in
            func cell(_ c: Int?) -> String { c.flatMap { line[safe: $0] }.map(clean) ?? "" }
            guard !cell(name).isEmpty else { return nil }
            var r = CollectrRow(id: i)
            r.name = cell(name); r.portfolio = cell(at.portfolio); r.set = cell(at.set); r.number = cell(at.number); r.variance = cell(at.variance)
            r.grade = cell(at.grade); r.condition = cell(at.condition); r.watched = ["true", "yes", "1"].contains(cell(at.watch).lowercased())
            if at.category != nil { r.category = cell(at.category) }
            r.paid = price(cell(at.paid)); r.ownPrice = price(cell(at.own))
            r.quantity = at.quantity == nil ? 1 : max(0, Int(Double(cell(at.quantity)) ?? 1))
            r.added = day(cell(at.added))
            r.notes = cell(at.notes).trimmingCharacters(in: CharacterSet(charactersIn: "; "))
            return r
        }
        guard !rows.isEmpty else { throw Problem.empty }
        return rows
    }

    /// Collectr writes some blanks as two broken letters.
    private static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: "Â\u{A0}", with: " ").replacingOccurrences(of: "\u{A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// No price and a price of nothing are the same there.
    private static func price(_ s: String) -> Double? { Money.typed(s, locale: Locale(identifier: "en_US")).flatMap { $0 > 0 ? $0 : nil } }
    private static func day(_ s: String) -> DateComponents? {
        let n = s.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard n.count == 3, (1990...2200).contains(n[0]), (1...12).contains(n[1]), (1...31).contains(n[2]) else { return nil }
        return DateComponents(year: n[0], month: n[1], day: n[2])
    }

    /// The table in a text with commas, or with semicolons or tabs as some programs save it. A cell in quotes may hold any of them, and new lines.
    static func cells(_ text: String) -> [[String]] {
        let first = text.prefix { !$0.isNewline }
        let comma = [Character(","), ";", "\t"].max { a, b in first.filter { $0 == a }.count < first.filter { $0 == b }.count } ?? ","
        var table: [[String]] = [], line: [String] = [], cell = "", quoted = false
        var rest = Substring(text)
        if rest.first == "\u{FEFF}" { rest.removeFirst() }
        while let c = rest.popFirst() {
            if quoted {
                if c != "\"" { cell.append(c) } else if rest.first == "\"" { cell.append("\""); rest.removeFirst() } else { quoted = false }
            } else if c == "\"" { quoted = true
            } else if c == comma { line.append(cell); cell = ""
            } else if c.isNewline {
                line.append(cell); cell = ""
                if line.contains(where: { !$0.isEmpty }) { table.append(line) }
                line = []
            } else { cell.append(c) }
        }
        line.append(cell)
        if line.contains(where: { !$0.isEmpty }) { table.append(line) }
        return table
    }
}
