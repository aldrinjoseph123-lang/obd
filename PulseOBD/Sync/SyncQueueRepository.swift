import Foundation
import SQLite3
import BackgroundTasks

private let SYNC_SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

struct QueuedSyncEnvelope: Identifiable, Equatable, Sendable {
    let id: String
    let tripId: String
    let payloadJSON: String
    let createdAt: Date
    let acked: Bool
    var byteSize: Int { payloadJSON.utf8.count }
}

/// Durable SQLite WAL ring queue for Unified Sync Envelopes with idempotent acks and 500 MB rolling quota eviction.
actor SyncQueueRepository {
    static let backgroundTaskIdentifier = "com.pulseobd.ios.sync"
    private var db: OpaquePointer?

    init(baseDirectory: URL? = nil) {
        let docs = baseDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dbURL = docs.appendingPathComponent("sync_queue.sqlite")
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)

        var handle: OpaquePointer?
        if sqlite3_open_v2(dbURL.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK {
            self.db = handle
            try? FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: dbURL.path
            )
            Self.exec("PRAGMA journal_mode=WAL;", on: handle)
            Self.exec("""
            CREATE TABLE IF NOT EXISTS sync_envelopes (
                id TEXT PRIMARY KEY,
                trip_id TEXT NOT NULL,
                payload_json TEXT NOT NULL,
                created_at_ms INTEGER NOT NULL,
                acked INTEGER NOT NULL DEFAULT 0
            );
            CREATE INDEX IF NOT EXISTS idx_sync_acked_ts ON sync_envelopes(acked, created_at_ms);
            """, on: handle)
        }
    }

    func close() {
        if let db {
            sqlite3_close_v2(db)
            self.db = nil
        }
    }

    deinit {
        if let db { sqlite3_close_v2(db) }
    }

    func enqueue(_ envelope: UnifiedSyncEnvelope) throws {
        guard let db else { throw OBDError.storageFailure("Sync queue closed") }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(envelope)
        guard let json = String(data: data, encoding: .utf8) else { return }

        let sql = "INSERT OR REPLACE INTO sync_envelopes (id, trip_id, payload_json, created_at_ms, acked) VALUES (?, ?, ?, ?, 0);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw OBDError.storageFailure("Failed to prepare sync insert")
        }
        defer { sqlite3_finalize(stmt) }

        let id = "\(envelope.metadata.tripId)_\(envelope.syncMode)"
        sqlite3_bind_text(stmt, 1, id, -1, SYNC_SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, envelope.metadata.tripId, -1, SYNC_SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 3, json, -1, SYNC_SQLITE_TRANSIENT)
        sqlite3_bind_int64(stmt, 4, Int64(Date().timeIntervalSince1970 * 1000.0))
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw OBDError.storageFailure("Failed to insert sync envelope")
        }
    }

    func pendingEnvelopes(limit: Int = 50) -> [QueuedSyncEnvelope] {
        fetch(whereClause: "WHERE acked = 0", limit: limit)
    }

    func allCounts() -> (pending: Int, acked: Int, totalBytes: Int64) {
        let pending = scalarInt("SELECT COUNT(*) FROM sync_envelopes WHERE acked = 0;")
        let acked = scalarInt("SELECT COUNT(*) FROM sync_envelopes WHERE acked = 1;")
        let bytes = Int64(scalarInt("SELECT COALESCE(SUM(LENGTH(payload_json)), 0) FROM sync_envelopes;"))
        return (pending, acked, bytes)
    }

    func markAcked(id: String) {
        guard let db else { return }
        let sql = "UPDATE sync_envelopes SET acked = 1 WHERE id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, id, -1, SYNC_SQLITE_TRANSIENT)
        _ = sqlite3_step(stmt)
    }

    /// Evicts oldest acked envelopes whenever stored queue bytes exceed `quotaBytes` (default 500 MB).
    func evictAckedIfNeeded(quotaBytes: Int64 = 500 * 1024 * 1024) {
        guard let db else { return }
        var total = Int64(scalarInt("SELECT COALESCE(SUM(LENGTH(payload_json)), 0) FROM sync_envelopes;"))
        guard total > quotaBytes else { return }

        let ackedRows = fetch(whereClause: "WHERE acked = 1", limit: 200)
        for row in ackedRows {
            guard total > quotaBytes else { break }
            let del = "DELETE FROM sync_envelopes WHERE id = ?;"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, del, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, row.id, -1, SYNC_SQLITE_TRANSIENT)
                _ = sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
            total -= Int64(row.byteSize)
        }
    }

    /// Uploads pending envelopes to a user-configured HTTPS endpoint when available (local-only if endpoint is empty).
    func flushToCloudIfConfigured(endpointURLString: String?) async -> Int {
        guard let raw = endpointURLString?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let url = URL(string: raw) else {
            return 0
        }
        let pending = pendingEnvelopes(limit: 20)
        var uploaded = 0
        for item in pending {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = item.payloadJSON.data(using: .utf8)
            if let (_, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200...299).contains(http.statusCode) {
                markAcked(id: item.id)
                uploaded += 1
            } else {
                break
            }
        }
        evictAckedIfNeeded()
        return uploaded
    }

    private func fetch(whereClause: String, limit: Int) -> [QueuedSyncEnvelope] {
        guard let db else { return [] }
        let sql = "SELECT id, trip_id, payload_json, created_at_ms, acked FROM sync_envelopes \(whereClause) ORDER BY created_at_ms ASC LIMIT ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(limit))

        var out: [QueuedSyncEnvelope] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
            let tripId = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            let json = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            let tsMs = sqlite3_column_int64(stmt, 3)
            let acked = sqlite3_column_int(stmt, 4) != 0
            out.append(QueuedSyncEnvelope(id: id, tripId: tripId, payloadJSON: json, createdAt: Date(timeIntervalSince1970: Double(tsMs) / 1000.0), acked: acked))
        }
        return out
    }

    private func scalarInt(_ sql: String) -> Int {
        guard let db else { return 0 }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : 0
    }

    private static func exec(_ sql: String, on db: OpaquePointer?) {
        guard let db else { return }
        _ = sqlite3_exec(db, sql, nil, nil, nil)
    }
}
