import Foundation
import SQLite3

private let SQLITE_TRANSIENT_DESTRUCTOR = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

enum SQLiteError: LocalizedError, Sendable {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case executeFailed(String)

    var errorDescription: String? {
        switch self {
        case .openFailed(let msg): "SQLite open failed: \(msg)"
        case .prepareFailed(let msg): "SQLite prepare failed: \(msg)"
        case .stepFailed(let msg): "SQLite step failed: \(msg)"
        case .executeFailed(let msg): "SQLite execute failed: \(msg)"
        }
    }
}

enum SQLiteValue: Sendable {
    case null
    case int64(Int64)
    case double(Double)
    case text(String)
}

/// Lightweight, zero-dependency SQLite3 wrapper supporting WAL mode, FTS5, and typed prepared statements.
final class SQLiteConnection {
    private var db: OpaquePointer?

    init(path: String) throws {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let result = sqlite3_open_v2(path, &handle, flags, nil)
        guard result == SQLITE_OK, let handle else {
            let message = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown error (\(result))"
            if let handle { sqlite3_close(handle) }
            throw SQLiteError.openFailed(message)
        }
        self.db = handle
        try execute("PRAGMA journal_mode=WAL;")
        try execute("PRAGMA synchronous=NORMAL;")
        try execute("PRAGMA foreign_keys=ON;")
        try execute("PRAGMA busy_timeout=5000;")
        try execute("PRAGMA temp_store=MEMORY;")
        try execute("PRAGMA cache_size=-8000;")
        if path != ":memory:" {
            try? execute("PRAGMA mmap_size=67108864;")
        }
    }

    deinit {
        if let db {
            sqlite3_close_v2(db)
        }
    }

    func execute(_ sql: String) throws {
        var errorPtr: UnsafeMutablePointer<CChar>?
        let code = sqlite3_exec(db, sql, nil, nil, &errorPtr)
        if code != SQLITE_OK {
            let message = errorPtr.map { String(cString: $0) } ?? lastErrorMessage()
            sqlite3_free(errorPtr)
            throw SQLiteError.executeFailed(message)
        }
    }

    func transaction<T>(_ block: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            let value = try block()
            try execute("COMMIT;")
            return value
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    @discardableResult
    func run(_ sql: String, bindings: [SQLiteValue] = []) throws -> Int {
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        try bind(bindings, to: stmt)
        let code = sqlite3_step(stmt)
        guard code == SQLITE_DONE || code == SQLITE_ROW else {
            throw SQLiteError.stepFailed(lastErrorMessage())
        }
        return Int(sqlite3_changes(db))
    }

    /// Runs one statement for many rows, preparing (parsing + planning) it only once.
    /// Sync batches of up to 1,000 listens previously re-prepared the same SQL for every row.
    @discardableResult
    func runBatch(_ sql: String, rows: [[SQLiteValue]]) throws -> Int {
        guard !rows.isEmpty else { return 0 }
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        var affected = 0
        for bindings in rows {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            try bind(bindings, to: stmt)
            let code = sqlite3_step(stmt)
            guard code == SQLITE_DONE || code == SQLITE_ROW else {
                throw SQLiteError.stepFailed(lastErrorMessage())
            }
            affected += Int(sqlite3_changes(db))
        }
        return affected
    }

    func query<T>(_ sql: String, bindings: [SQLiteValue] = [], map: (SQLiteRow) throws -> T) throws -> [T] {
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        try bind(bindings, to: stmt)

        var rows: [T] = []
        while true {
            let code = sqlite3_step(stmt)
            if code == SQLITE_ROW {
                rows.append(try map(SQLiteRow(statement: stmt)))
            } else if code == SQLITE_DONE {
                break
            } else {
                throw SQLiteError.stepFailed(lastErrorMessage())
            }
        }
        return rows
    }

    func queryOne<T>(_ sql: String, bindings: [SQLiteValue] = [], map: (SQLiteRow) throws -> T) throws -> T? {
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        try bind(bindings, to: stmt)

        let code = sqlite3_step(stmt)
        if code == SQLITE_ROW {
            return try map(SQLiteRow(statement: stmt))
        } else if code == SQLITE_DONE {
            return nil
        } else {
            throw SQLiteError.stepFailed(lastErrorMessage())
        }
    }

    func lastInsertRowID() -> Int64 {
        sqlite3_last_insert_rowid(db)
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw SQLiteError.prepareFailed("\(lastErrorMessage()) [SQL: \(sql)]")
        }
        return stmt
    }

    private func bind(_ values: [SQLiteValue], to stmt: OpaquePointer) throws {
        for (index, value) in values.enumerated() {
            let paramIndex = Int32(index + 1)
            let code: Int32
            switch value {
            case .null:
                code = sqlite3_bind_null(stmt, paramIndex)
            case .int64(let v):
                code = sqlite3_bind_int64(stmt, paramIndex, v)
            case .double(let v):
                code = sqlite3_bind_double(stmt, paramIndex, v)
            case .text(let s):
                code = sqlite3_bind_text(stmt, paramIndex, s, -1, SQLITE_TRANSIENT_DESTRUCTOR)
            }
            guard code == SQLITE_OK else {
                throw SQLiteError.prepareFailed(lastErrorMessage())
            }
        }
    }

    private func lastErrorMessage() -> String {
        guard let db else { return "Closed database" }
        return String(cString: sqlite3_errmsg(db))
    }
}

struct SQLiteRow {
    private let statement: OpaquePointer

    init(statement: OpaquePointer) {
        self.statement = statement
    }

    func isNull(_ index: Int32) -> Bool {
        sqlite3_column_type(statement, index) == SQLITE_NULL
    }

    func int64(_ index: Int32) -> Int64 {
        sqlite3_column_int64(statement, index)
    }

    func optionalInt64(_ index: Int32) -> Int64? {
        isNull(index) ? nil : sqlite3_column_int64(statement, index)
    }

    func int(_ index: Int32) -> Int {
        Int(sqlite3_column_int64(statement, index))
    }

    func string(_ index: Int32) -> String {
        guard let ptr = sqlite3_column_text(statement, index) else { return "" }
        return String(cString: ptr)
    }

    func optionalString(_ index: Int32) -> String? {
        guard !isNull(index), let ptr = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: ptr)
    }
}
