import Foundation

/// How large the marks for a card's versions are on its picture, and how many stand in a row. All of them are always there: the more
/// there are, the smaller they get, and when that would make them too small to read, they take another row.
struct BubblePlan: Equatable {
    let size: Double, columns: Int, rows: Int
    /// Between two marks, and how wide the rim around each is.
    var gap: Double { size * 0.14 }
    var rim: Double { max(1, size * 0.09) }
    var width: Double { size * Double(columns) + gap * Double(columns - 1) }
    var height: Double { size * Double(rows) + gap * Double(rows - 1) }

    /// - Parameter width: of the picture. The marks never get wider than it, nor higher than three tenths of it is high.
    init(count: Int, width: Double) {
        let n = max(count, 1), high = width * 88 / 63 * 0.3
        // One is as large as it always was. Several are a little smaller, so that they leave the picture to be seen.
        let most = n == 1 ? 22 : min(Double(max(14, 24 - 2 * n)), width * 0.22)
        func size(_ rows: Int) -> Double {
            let columns = (n + rows - 1) / rows
            return max(0, min(most, width / (Double(columns) * 1.14 - 0.14), high / (Double(rows) * 1.14 - 0.14)))
        }
        var rows = 1
        while rows < n, size(rows) < min(most, 12), size(rows + 1) > size(rows) { rows += 1 }
        self.size = size(rows); self.rows = rows; columns = (n + rows - 1) / rows
    }

    /// Which marks stand in a row, from the top. They read like text, and the last row is the one that may not be full.
    func row(_ r: Int, of count: Int) -> Range<Int> { min(r * columns, count)..<min((r + 1) * columns, count) }
}
