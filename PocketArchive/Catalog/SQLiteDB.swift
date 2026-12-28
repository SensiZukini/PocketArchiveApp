import Foundation
import SQLite3

/// Minimal read-only SQLite access for the large reference catalog. No third-party dependency.
///
/// The main thread has a connection of its own, so a page being drawn never waits for a long question asked in the background.
final class SQLiteDB: @unchecked Sendable {
    private let main: SQLiteConnection, others: SQLiteConnection

    init(readOnly url: URL) throws { main = try SQLiteConnection(url); others = try SQLiteConnection(url) }

    /// Lets the tables of a second file answer in the same queries. A name that both files have means the first one's.
    func attach(_ url: URL, as name: String) throws {
        for c in [main, others] { _ = try c.query("ATTACH DATABASE ? AS \(name)", [.text(url.path)]) { _ in 0 } }
    }

    enum Value { case text(String), int(Int), real(Double), null }

    /// Runs a query and maps each row. Parameters bind in order.
    func query<T>(_ sql: String, _ params: [Value] = [], map: (Row) -> T) throws -> [T] {
        try (Thread.isMainThread ? main : others).query(sql, params, map: map)
    }

    struct Row {
        let stmt: OpaquePointer?
        func string(_ i: Int32) -> String? {
            guard sqlite3_column_type(stmt, i) != SQLITE_NULL, let c = sqlite3_column_text(stmt, i) else { return nil }
            return String(cString: c)
        }
        func text(_ i: Int32) -> String { string(i) ?? "" }
        func double(_ i: Int32) -> Double? {
            sqlite3_column_type(stmt, i) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, i)
        }
        func int(_ i: Int32) -> Int? {
            sqlite3_column_type(stmt, i) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(stmt, i))
        }
    }
}

private final class SQLiteConnection {
    private var handle: OpaquePointer?
    private let lock = NSLock()

    init(_ url: URL) throws {
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK else {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            sqlite3_close(handle)
            throw CatalogError.open(msg)
        }
    }

    deinit { sqlite3_close(handle) }

    func query<T>(_ sql: String, _ params: [SQLiteDB.Value], map: (SQLiteDB.Row) -> T) throws -> [T] {
        lock.lock(); defer { lock.unlock() }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw CatalogError.query(String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, p) in params.enumerated() {
            let idx = Int32(i + 1)
            switch p {
            case .text(let s): sqlite3_bind_text(stmt, idx, s, -1, transient)
            case .int(let n): sqlite3_bind_int64(stmt, idx, Int64(n))
            case .real(let d): sqlite3_bind_double(stmt, idx, d)
            case .null: sqlite3_bind_null(stmt, idx)
            }
        }
        var out: [T] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW { out.append(map(SQLiteDB.Row(stmt: stmt))) }
            else if rc == SQLITE_DONE { break }
            else { throw CatalogError.query(String(cString: sqlite3_errmsg(handle))) }
        }
        return out
    }
}

enum CatalogError: Error, LocalizedError {
    case open(String), query(String), notInstalled
    var errorDescription: String? {
        switch self {
        case .open(let m): "Could not open catalog: \(m)"
        case .query(let m): "Catalog query failed: \(m)"
        case .notInstalled: "No catalog pack is installed."
        }
    }
}
