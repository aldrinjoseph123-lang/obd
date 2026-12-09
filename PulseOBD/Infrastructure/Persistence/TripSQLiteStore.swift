import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Dedicated serialized SQLite writer/reader for high-frequency telemetry samples, ELM327 exchanges, and diagnostic events.
actor TripSQLiteStore {
    private var db: OpaquePointer?
    private let fileURL: URL

    private var pendingSamples: [DecodedReading] = []
    private var pendingExchanges: [ELM327Exchange] = []
    private var pendingEvents: [DiagnosticEventRecord] = []

    init(fileURL: URL) throws {
        self.fileURL = fileURL
        let parent = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

        var handle: OpaquePointer?
        if sqlite3_open_v2(fileURL.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) != SQLITE_OK {
            let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open SQLite"
            if let handle { sqlite3_close(handle) }
            throw OBDError.storageFailure(msg)
        }
        self.db = handle
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: fileURL.path
        )
        try Self.execute("PRAGMA journal_mode=WAL;", on: handle)
        try Self.execute("PRAGMA synchronous=NORMAL;", on: handle)
        try Self.createTables(on: handle)
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    func close() {
        try? flushBatch()
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
    }

    func enqueueSamples(_ samples: [DecodedReading]) {
        pendingSamples.append(contentsOf: samples)
        if pendingSamples.count >= 12 {
            try? flushBatch()
        }
    }

    func enqueueExchange(_ exchange: ELM327Exchange) {
        pendingExchanges.append(exchange)
        if pendingExchanges.count >= 8 {
            try? flushBatch()
        }
    }

    func enqueueEvent(_ event: DiagnosticEventRecord) {
        pendingEvents.append(event)
        try? flushBatch()
    }

    func flushBatch() throws {
        guard db != nil else { return }
        guard !pendingSamples.isEmpty || !pendingExchanges.isEmpty || !pendingEvents.isEmpty else { return }

        try execute("BEGIN IMMEDIATE;")
        do {
            if !pendingSamples.isEmpty {
                let sql = "INSERT INTO telemetry_samples (ts_ms, sensor_id, raw_hex, value, unit) VALUES (?, ?, ?, ?, ?);"
                var stmt: OpaquePointer?
                guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                    throw OBDError.storageFailure(lastErrorMessage())
                }
                defer { sqlite3_finalize(stmt) }

                for s in pendingSamples {
                    sqlite3_reset(stmt)
                    sqlite3_bind_int64(stmt, 1, Int64(s.timestamp.timeIntervalSince1970 * 1000.0))
                    sqlite3_bind_text(stmt, 2, s.sensorId, -1, SQLITE_TRANSIENT)
                    let hex = s.rawBytes.map { String(format: "%02X", $0) }.joined()
                    sqlite3_bind_text(stmt, 3, hex, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_double(stmt, 4, s.value)
                    sqlite3_bind_text(stmt, 5, s.unit, -1, SQLITE_TRANSIENT)
                    guard sqlite3_step(stmt) == SQLITE_DONE else {
                        throw OBDError.storageFailure(lastErrorMessage())
                    }
                }
                pendingSamples.removeAll(keepingCapacity: true)
            }

            if !pendingExchanges.isEmpty {
                let sql = "INSERT INTO protocol_exchanges (ts_ms, command, response, latency_ms) VALUES (?, ?, ?, ?);"
                var stmt: OpaquePointer?
                guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                    throw OBDError.storageFailure(lastErrorMessage())
                }
                defer { sqlite3_finalize(stmt) }

                for e in pendingExchanges {
                    sqlite3_reset(stmt)
                    sqlite3_bind_int64(stmt, 1, Int64(e.timestamp.timeIntervalSince1970 * 1000.0))
                    sqlite3_bind_text(stmt, 2, e.command, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(stmt, 3, e.response, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_double(stmt, 4, e.latencyMs)
                    guard sqlite3_step(stmt) == SQLITE_DONE else {
                        throw OBDError.storageFailure(lastErrorMessage())
                    }
                }
                pendingExchanges.removeAll(keepingCapacity: true)
            }

            if !pendingEvents.isEmpty {
                let sql = "INSERT INTO diagnostic_events (id, ts_ms, category, severity, command, raw_reply, message, correlation_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?);"
                var stmt: OpaquePointer?
                guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                    throw OBDError.storageFailure(lastErrorMessage())
                }
                defer { sqlite3_finalize(stmt) }

                for ev in pendingEvents {
                    sqlite3_reset(stmt)
                    sqlite3_bind_text(stmt, 1, ev.id, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int64(stmt, 2, Int64(ev.timestamp.timeIntervalSince1970 * 1000.0))
                    sqlite3_bind_text(stmt, 3, ev.category.rawValue, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(stmt, 4, ev.severity.rawValue, -1, SQLITE_TRANSIENT)
                    if let cmd = ev.command {
                        sqlite3_bind_text(stmt, 5, cmd, -1, SQLITE_TRANSIENT)
                    } else {
                        sqlite3_bind_null(stmt, 5)
                    }
                    if let raw = ev.rawReply {
                        sqlite3_bind_text(stmt, 6, raw, -1, SQLITE_TRANSIENT)
                    } else {
                        sqlite3_bind_null(stmt, 6)
                    }
                    sqlite3_bind_text(stmt, 7, ev.message, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(stmt, 8, ev.correlationId, -1, SQLITE_TRANSIENT)
                    guard sqlite3_step(stmt) == SQLITE_DONE else {
                        throw OBDError.storageFailure(lastErrorMessage())
                    }
                }
                pendingEvents.removeAll(keepingCapacity: true)
            }

            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    // MARK: - Queries for Offline Inspection & Replay

    func counts() -> (samples: Int, exchanges: Int, events: Int) {
        (
            scalarCount("SELECT COUNT(*) FROM telemetry_samples;"),
            scalarCount("SELECT COUNT(*) FROM protocol_exchanges;"),
            scalarCount("SELECT COUNT(*) FROM diagnostic_events;")
        )
    }

    func fetchSamples(sensorId: String? = nil, limit: Int = 2000) -> [StoredTelemetrySample] {
        guard let db else { return [] }
        let sql = sensorId == nil
            ? "SELECT id, ts_ms, sensor_id, raw_hex, value, unit FROM telemetry_samples ORDER BY id ASC LIMIT ?;"
            : "SELECT id, ts_ms, sensor_id, raw_hex, value, unit FROM telemetry_samples WHERE sensor_id = ? ORDER BY id ASC LIMIT ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        if let sensorId {
            sqlite3_bind_text(stmt, 1, sensorId, -1, SQLITE_TRANSIENT)
            sqlite3_bind_int(stmt, 2, Int32(limit))
        } else {
            sqlite3_bind_int(stmt, 1, Int32(limit))
        }

        var rows: [StoredTelemetrySample] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqlite3_column_int64(stmt, 0)
            let tsMs = sqlite3_column_int64(stmt, 1)
            let sid = colText(stmt, 2) ?? ""
            let hex = colText(stmt, 3) ?? ""
            let val = sqlite3_column_double(stmt, 4)
            let unit = colText(stmt, 5) ?? ""
            rows.append(
                StoredTelemetrySample(
                    id: id,
                    timestamp: Date(timeIntervalSince1970: Double(tsMs) / 1000.0),
                    sensorId: sid,
                    rawHex: hex,
                    value: val,
                    unit: unit
                )
            )
        }
        return rows
    }

    func fetchExchanges(limit: Int = 2000) -> [StoredProtocolExchange] {
        guard let db else { return [] }
        let sql = "SELECT id, ts_ms, command, response, latency_ms FROM protocol_exchanges ORDER BY id ASC LIMIT ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(limit))

        var rows: [StoredProtocolExchange] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqlite3_column_int64(stmt, 0)
            let tsMs = sqlite3_column_int64(stmt, 1)
            let cmd = colText(stmt, 2) ?? ""
            let resp = colText(stmt, 3) ?? ""
            let lat = sqlite3_column_double(stmt, 4)
            rows.append(
                StoredProtocolExchange(
                    id: id,
                    timestamp: Date(timeIntervalSince1970: Double(tsMs) / 1000.0),
                    command: cmd,
                    response: resp,
                    latencyMs: lat
                )
            )
        }
        return rows
    }

    func fetchDiagnosticEvents(limit: Int = 1000) -> [DiagnosticEventRecord] {
        guard let db else { return [] }
        let sql = "SELECT id, ts_ms, category, severity, command, raw_reply, message, correlation_id FROM diagnostic_events ORDER BY ts_ms ASC LIMIT ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(limit))

        var rows: [DiagnosticEventRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = colText(stmt, 0) ?? UUID().uuidString
            let tsMs = sqlite3_column_int64(stmt, 1)
            let cat = DiagnosticCategory(rawValue: colText(stmt, 2) ?? "") ?? .elm327
            let sev = DiagnosticSeverity(rawValue: colText(stmt, 3) ?? "") ?? .info
            let cmd = colText(stmt, 4)
            let raw = colText(stmt, 5)
            let msg = colText(stmt, 6) ?? ""
            let corr = colText(stmt, 7) ?? ""
            rows.append(
                DiagnosticEventRecord(
                    id: id,
                    timestamp: Date(timeIntervalSince1970: Double(tsMs) / 1000.0),
                    category: cat,
                    severity: sev,
                    command: cmd,
                    rawReply: raw,
                    message: msg,
                    correlationId: corr
                )
            )
        }
        return rows
    }

    private static func createTables(on db: OpaquePointer?) throws {
        try execute("""
        CREATE TABLE IF NOT EXISTS telemetry_samples (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            ts_ms INTEGER NOT NULL,
            sensor_id TEXT NOT NULL,
            raw_hex TEXT NOT NULL,
            value REAL NOT NULL,
            unit TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_samples_sensor_ts ON telemetry_samples(sensor_id, ts_ms);

        CREATE TABLE IF NOT EXISTS protocol_exchanges (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            ts_ms INTEGER NOT NULL,
            command TEXT NOT NULL,
            response TEXT NOT NULL,
            latency_ms REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS diagnostic_events (
            id TEXT PRIMARY KEY,
            ts_ms INTEGER NOT NULL,
            category TEXT NOT NULL,
            severity TEXT NOT NULL,
            command TEXT,
            raw_reply TEXT,
            message TEXT NOT NULL,
            correlation_id TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_diag_ts ON diagnostic_events(ts_ms);
        """, on: db)
    }

    private func colText(_ stmt: OpaquePointer?, _ idx: Int32) -> String? {
        sqlite3_column_text(stmt, idx).map { String(cString: $0) }
    }

    private func scalarCount(_ sql: String) -> Int {
        guard let db else { return 0 }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int(stmt, 0)) : 0
    }

    private func execute(_ sql: String) throws {
        try Self.execute(sql, on: db)
    }

    private static func execute(_ sql: String, on db: OpaquePointer?) throws {
        guard let db else { throw OBDError.storageFailure("SQLite closed") }
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(db))
            if let errMsg { sqlite3_free(errMsg) }
            throw OBDError.storageFailure(msg)
        }
    }

    private func lastErrorMessage() -> String {
        db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "SQLite error"
    }
}
