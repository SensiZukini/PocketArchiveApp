import Foundation

/// Where every tile of a wall goes, worked out before any of them is drawn.
///
/// SwiftUI's lazy stacks guess how tall the rows are that aren't there yet, and move the whole page when a guess was wrong:
/// a heading slid under the bar, a gap opened above it, and the place one came back to was another one than before.
struct WallPlan: Equatable {
    /// What stands under a picture. Its name takes a second line, or a third, where the picture is too narrow for it.
    struct Caption: Equatable {
        /// How high all of it is with the name on one line, and how much every other line adds.
        var height = 0.0, line = 0.0
        /// The least width at which the name takes one line, and the least at which it takes two.
        var one = 0.0, two = 0.0
        /// The same for a second text that may take more than a line, such as a version's name.
        var line2 = 0.0, one2 = 0.0, two2 = 0.0
        func height(_ width: Double) -> Double {
            height + (width >= one ? 0 : width >= two ? line : 2 * line) + (width >= one2 ? 0 : width >= two2 ? line2 : 2 * line2)
        }
    }
    struct Row: Equatable {
        let tiles: Range<Int>
        /// Width to height of the pictures that fill the page's width, added up, and the gaps between them.
        let wide: Double, gaps: Double
    }
    /// Width to height of every picture, and what stands under it.
    let shapes: [Double], captions: [Caption]
    let rows: [Row]
    let gap: Double, between: Double
    private let rowOf: [Int]

    private init(shapes: [Double], captions: [Caption], rows: [Row], gap: Double, between: Double) {
        self.shapes = shapes; self.captions = captions; self.rows = rows; self.gap = gap; self.between = between
        rowOf = rows.enumerated().flatMap { n, r in Array(repeating: n, count: r.tiles.count) }
    }

    /// Pictures of one shape, `columns` to a row. A last row that isn't full keeps to the left.
    static func grid(_ captions: [Caption], columns: Int, shape: Double, gap: Double, between: Double) -> WallPlan {
        let n = max(columns, 1)
        let rows = stride(from: 0, to: captions.count, by: n).map { from in
            Row(tiles: from..<min(from + n, captions.count), wide: shape * Double(n), gaps: gap * Double(n - 1))
        }
        return WallPlan(shapes: Array(repeating: shape, count: captions.count), captions: captions, rows: rows, gap: gap, between: between)
    }

    /// Pictures at their own proportions, like photos in an album: in reading order, every row as close to `goal` times as wide
    /// as it is high as they come.
    static func album(_ shapes: [Double], goal: Double, captions: [Caption], gap: Double, between: Double) -> WallPlan {
        var rows: [Row] = [], from = 0, sum = 0.0
        func close(_ to: Int) {
            guard to > from else { return }
            // One that isn't nearly full stays about as low as the others instead of filling the width.
            rows.append(Row(tiles: from..<to, wide: max(sum, goal * 0.72), gaps: gap * Double(to - from - 1)))
            from = to; sum = 0
        }
        for (i, s) in shapes.enumerated() {
            if sum > 0 && sum + s > goal && goal - sum < sum + s - goal { close(i) }
            sum += s
            if sum >= goal { close(i + 1) }
        }
        close(shapes.count)
        return WallPlan(shapes: shapes, captions: captions, rows: rows, gap: gap, between: between)
    }

    /// How high the pictures of a row are on a page this wide.
    private func high(_ r: Row, _ width: Double) -> Double { max(0, (width - r.gaps) / r.wide) }

    /// Where each row begins, and at the end where another one would.
    func tops(_ width: Double) -> [Double] {
        var out: [Double] = [], y = 0.0
        out.reserveCapacity(rows.count + 1)
        for r in rows {
            let h = high(r, width)
            var under = 0.0
            for t in r.tiles { under = max(under, captions[t].height(h * shapes[t])) }   // a row is as tall as its tallest
            out.append(y); y += h + under + between
        }
        out.append(y)
        return out
    }
    func height(_ tops: [Double]) -> Double { rows.isEmpty ? 0 : tops[rows.count] - between }

    /// A tile's upper left corner and its width.
    func place(_ tile: Int, _ width: Double, _ tops: [Double]) -> (x: Double, y: Double, width: Double) {
        guard rowOf.indices.contains(tile) else { return (0, 0, 0) }
        let row = rows[rowOf[tile]], h = high(row, width)
        let x = shapes[row.tiles.lowerBound..<tile].reduce(0) { $0 + $1 * h + gap }
        return (x, tops[rowOf[tile]], h * shapes[tile])
    }

    /// The tiles of the rows that reach into this stretch of the wall. Where there are none, those of the nearest row.
    func tiles(from: Double, to: Double, _ tops: [Double]) -> Range<Int> {
        let near = Self.rows(tops, from: from, to: to)
        return near.isEmpty ? 0..<0 : rows[near.lowerBound].tiles.lowerBound..<rows[near.upperBound - 1].tiles.upperBound
    }

    /// The rows that reach into a stretch, when `tops` says where each begins and where one more would.
    static func rows(_ tops: [Double], from: Double, to: Double) -> Range<Int> {
        let count = tops.count - 1
        guard count > 0 else { return 0..<0 }
        // The first row that ends below `from`, and the last one that begins above `to`.
        let first = min(Self.first(count) { tops[$0 + 1] > from }, count - 1)
        return first..<max(first + 1, Self.first(count) { tops[$0] >= to })
    }
    /// The first of `count` numbers for which something holds that then holds for all after it.
    private static func first(_ count: Int, _ holds: (Int) -> Bool) -> Int {
        var low = 0, high = count
        while low < high { let mid = (low + high) / 2; if holds(mid) { high = mid } else { low = mid + 1 } }
        return low
    }
}

/// How wide names are in a font, without laying any of them out. Every letter is measured once, so thirty thousand names take no
/// longer than a few milliseconds. A name may come out a little narrower than this, where two of its letters go well together, but
/// not wider: at worst there is a line's space left under it.
final class LetterWidths {
    private let measure: (Unicode.Scalar) -> Double
    private var latin = [Double](repeating: -1, count: 128), others: [Unicode.Scalar: Double] = [:]
    /// Where the words of the name end, measured from its beginning.
    private var ends: [Double] = []

    init(_ measure: @escaping (Unicode.Scalar) -> Double) { self.measure = measure }

    private func width(_ letter: Unicode.Scalar) -> Double {
        let n = Int(letter.value)
        if n < 128 {
            if latin[n] < 0 { latin[n] = measure(letter) }
            return latin[n]
        }
        if let known = others[letter] { return known }
        let w = measure(letter)
        others[letter] = w
        return w
    }

    /// The least width at which a name takes one line, and the least at which it takes two.
    func needs(_ name: String) -> (one: Double, two: Double) {
        ends.removeAll(keepingCapacity: true)
        var all = 0.0
        for letter in name.unicodeScalars {
            if letter == " " { ends.append(all) }
            all += width(letter)
        }
        guard !ends.isEmpty else { return (all, all) }
        let blank = width(" ")
        return (all, ends.reduce(all) { min($0, max($1, all - $1 - blank)) })
    }

    /// How many lines the longest of these names takes at a width: one, two or more. For tiles in a row that should be equally tall.
    func lines(_ names: some Sequence<String>, at width: Double) -> Int {
        names.reduce(1) { most, name in
            let n = needs(name)
            return max(most, width >= n.one ? 1 : width >= n.two ? 2 : 3)
        }
    }
}

/// Where the rows of a long list are. Those that have been on the screen are as tall as they were then, and the others as tall as
/// those on average. So nothing one has scrolled past ever moves again.
///
/// Heights belong to a width: SwiftUI may ask about several in turn, and what it learns at one never changes its answer at another.
/// It may also ask from another thread than the view that owns this.
final class RowHeights<ID: Hashable>: @unchecked Sendable {
    private let lock = NSLock()
    private var ids: [ID] = [], columns = 1, between = 0.0, guess = 0.0, size: AnyHashable?
    private var version = 0

    private struct Page {
        /// In quarters of a point.
        let width: Int
        /// Also of tiles the list doesn't show at the moment.
        var known: [ID: Double] = [:]
        /// The same for the tiles it does show, in their order; less than nothing for one that isn't known.
        var now: [Double]
        var places: [Double]?
    }
    /// The widths heights are known for. The last one something was learned at comes first.
    private var pages: [Page] = []

    /// What the list shows from now on, `columns` to a row. `guess` is how tall a row is, more or less, and `size` whatever else
    /// the heights depend on. Gives back a number that is another one after a change.
    func show(_ ids: [ID], columns: Int, between: Double, guess: Double, size: AnyHashable) -> Int {
        lock.lock(); defer { lock.unlock() }
        if size != self.size { pages = []; self.size = size; self.ids = [] }
        if ids != self.ids || columns != self.columns || between != self.between {
            self.ids = ids; self.columns = max(columns, 1); self.between = between; self.guess = guess
            for p in pages.indices { let known = pages[p].known; pages[p].now = ids.map { known[$0] ?? -1 }; pages[p].places = nil }
            version += 1
        }
        return version
    }

    /// A tile was laid out on a page this wide and is this tall.
    func learn(_ height: Double, tile: Int, page: Double) {
        lock.lock(); defer { lock.unlock() }
        guard ids.indices.contains(tile) else { return }
        let width = Int((page * 4).rounded())
        if pages.first?.width != width {
            if let p = pages.firstIndex(where: { $0.width == width }) { pages.insert(pages.remove(at: p), at: 0) }
            else { pages = [Page(width: width, now: Array(repeating: -1, count: ids.count))] + pages.prefix(3) }   // upright, sideways, and what a page is asked on its way
        }
        guard pages[0].now[tile] != height else { return }
        pages[0].now[tile] = height; pages[0].known[ids[tile]] = height; pages[0].places = nil
    }

    /// Where each row begins on a page this wide, and at the end where another one would.
    func tops(_ page: Double) -> [Double] {
        lock.lock(); defer { lock.unlock() }
        let width = Int((page * 4).rounded())
        // Where nothing is known about a width, the last one is the best guess.
        guard let p = pages.firstIndex(where: { $0.width == width }) ?? pages.indices.first else { return tops([Double](repeating: -1, count: ids.count)) }
        if let places = pages[p].places { return places }
        let out = tops(pages[p].now)
        pages[p].places = out
        return out
    }
    private func tops(_ now: [Double]) -> [Double] {
        // A row is as tall as its tallest tile.
        let rows = stride(from: 0, to: now.count, by: columns).map { from in now[from..<min(from + columns, now.count)].max() ?? -1 }
        let seen = rows.filter { $0 >= 0 }, usual = seen.isEmpty ? guess : seen.reduce(0, +) / Double(seen.count)
        var out: [Double] = [], y = 0.0
        out.reserveCapacity(rows.count + 1)
        for r in rows { out.append(y); y += (r < 0 ? usual : r) + between }
        out.append(y)
        return out
    }
}
