import Foundation

/// Where every tile of a wall goes, worked out before any of them is drawn.
///
/// SwiftUI's lazy stacks guess how tall the rows are that aren't there yet, and move the whole page when a guess was wrong:
/// a heading slid under the bar, a gap opened above it, and the place one came back to was another one than before.
struct WallPlan: Equatable {
    struct Row: Equatable {
        let tiles: Range<Int>
        /// Width to height of the pictures that fill the page's width, added up, and the gaps between them.
        let wide: Double, gaps: Double
        /// The height of what stands under the pictures.
        let caption: Double
    }
    /// Width to height of every picture.
    let shapes: [Double]
    let rows: [Row]
    let gap: Double, between: Double
    private let rowOf: [Int]

    private init(shapes: [Double], rows: [Row], gap: Double, between: Double) {
        self.shapes = shapes; self.rows = rows; self.gap = gap; self.between = between
        rowOf = rows.enumerated().flatMap { n, r in Array(repeating: n, count: r.tiles.count) }
    }

    /// Pictures of one shape, `columns` to a row, each with its own height of lines under it. A last row that isn't full
    /// keeps to the left.
    static func grid(_ captions: [Double], columns: Int, shape: Double, gap: Double, between: Double) -> WallPlan {
        let n = max(columns, 1)
        let rows = stride(from: 0, to: captions.count, by: n).map { from in
            let tiles = from..<min(from + n, captions.count)
            return Row(tiles: tiles, wide: shape * Double(n), gaps: gap * Double(n - 1), caption: captions[tiles].max() ?? 0)
        }
        return WallPlan(shapes: Array(repeating: shape, count: captions.count), rows: rows, gap: gap, between: between)
    }

    /// Pictures at their own proportions, like photos in an album: in reading order, every row as close to `goal` times as wide
    /// as it is high as they come.
    static func album(_ shapes: [Double], goal: Double, caption: Double, gap: Double, between: Double) -> WallPlan {
        var rows: [Row] = [], from = 0, sum = 0.0
        func close(_ to: Int) {
            guard to > from else { return }
            // One that isn't nearly full stays about as low as the others instead of filling the width.
            rows.append(Row(tiles: from..<to, wide: max(sum, goal * 0.72), gaps: gap * Double(to - from - 1), caption: caption))
            from = to; sum = 0
        }
        for (i, s) in shapes.enumerated() {
            if sum > 0 && sum + s > goal && goal - sum < sum + s - goal { close(i) }
            sum += s
            if sum >= goal { close(i + 1) }
        }
        close(shapes.count)
        return WallPlan(shapes: shapes, rows: rows, gap: gap, between: between)
    }

    /// How high the pictures of a row are on a page this wide.
    private func high(_ r: Row, _ width: Double) -> Double { max(0, (width - r.gaps) / r.wide) }

    /// Where each row begins, and at the end where another one would.
    func tops(_ width: Double) -> [Double] {
        var out: [Double] = [], y = 0.0
        out.reserveCapacity(rows.count + 1)
        for r in rows { out.append(y); y += high(r, width) + r.caption + between }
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

/// Where the rows of a long list are. Those that have been on the screen are as tall as they were then, and the others as tall as
/// those on average. So nothing one has scrolled past ever moves again.
///
/// SwiftUI may ask from another thread than the view that owns this.
final class RowHeights<ID: Hashable>: @unchecked Sendable {
    private let lock = NSLock()
    private var ids: [ID] = [], columns = 1, between = 0.0, guess = 0.0, size: AnyHashable?
    /// How wide a tile is, in tenths of a point.
    private var width = 0
    /// By width and tile, also of tiles the list doesn't show at the moment.
    private var known: [Int: [ID: Double]] = [:]
    /// The same for the tiles it does show, in their order; less than nothing for one that isn't known.
    private var now: [Double] = []
    private var places: [Double]?
    private var version = 0

    /// What the list shows from now on, `columns` to a row. `guess` is how tall a row is, more or less, and `size` whatever else
    /// the heights depend on. Gives back a number that is another one after a change.
    func show(_ ids: [ID], columns: Int, between: Double, guess: Double, size: AnyHashable) -> Int {
        lock.lock(); defer { lock.unlock() }
        if size != self.size { known = [:]; self.size = size; self.ids = [] }
        if ids != self.ids || columns != self.columns || between != self.between {
            self.ids = ids; self.columns = max(columns, 1); self.between = between; self.guess = guess
            recall(); version += 1
        }
        return version
    }

    /// A tile was laid out and is this tall.
    func learn(_ height: Double, tile: Int, width: Double) {
        lock.lock(); defer { lock.unlock() }
        guard ids.indices.contains(tile) else { return }
        if Int(width * 10) != self.width { self.width = Int(width * 10); recall() }
        guard now[tile] != height else { return }
        now[tile] = height; known[self.width, default: [:]][ids[tile]] = height; places = nil
    }
    private func recall() { let heights = known[width] ?? [:]; now = ids.map { heights[$0] ?? -1 }; places = nil }

    /// Where each row begins, and at the end where another one would.
    var tops: [Double] {
        lock.lock(); defer { lock.unlock() }
        if let places { return places }
        // A row is as tall as its tallest tile.
        let rows = stride(from: 0, to: ids.count, by: columns).map { from in now[from..<min(from + columns, ids.count)].max() ?? -1 }
        let seen = rows.filter { $0 >= 0 }, usual = seen.isEmpty ? guess : seen.reduce(0, +) / Double(seen.count)
        var out: [Double] = [], y = 0.0
        out.reserveCapacity(rows.count + 1)
        for r in rows { out.append(y); y += (r < 0 ? usual : r) + between }
        out.append(y); places = out
        return out
    }
}
