//
//  PortfolioBackup.swift
//  PortfolioTracker
//

import Foundation
import SwiftUI
import UniformTypeIdentifiers
import SQLite3

extension UTType {
    static var sqliteDatabase: UTType {
        UTType(filenameExtension: "db")
            ?? UTType(filenameExtension: "sqlite")
            ?? UTType(filenameExtension: "sqlite3")
            ?? .data
    }
    
    static var sqliteImportTypes: [UTType] {
        var types: [UTType] = [.sqliteDatabase, .data]
        if let sqliteType = UTType(filenameExtension: "sqlite") {
            types.append(sqliteType)
        }
        if let sqlite3Type = UTType(filenameExtension: "sqlite3") {
            types.append(sqlite3Type)
        }
        return types
    }
}

struct SQLiteDatabaseDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.sqliteDatabase, .data] }
    
    let data: Data
    
    init(data: Data) {
        self.data = data
    }
    
    init(configuration: ReadConfiguration) throws {
        guard let regularFileContents = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        data = regularFileContents
    }
    
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

enum SQLiteDatabaseManager {
    static func checkpointDatabase(at url: URL) throws {
        var database: OpaquePointer?
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            throw DatabaseError.openFailed(message: currentErrorMessage(for: database))
        }
        defer {
            sqlite3_close(database)
        }
        
        guard sqlite3_exec(database, "PRAGMA wal_checkpoint(FULL);", nil, nil, nil) == SQLITE_OK else {
            throw DatabaseError.checkpointFailed(message: currentErrorMessage(for: database))
        }
    }
    
    static func replaceDatabase(at url: URL, with data: Data) throws {
        try removeDatabaseFiles(at: url)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: nil
        )
        try data.write(to: url, options: .atomic)
    }
    
    static func removeDatabaseFiles(at url: URL) throws {
        let fileManager = FileManager.default
        for candidateURL in [url, walURL(for: url), shmURL(for: url)] where fileManager.fileExists(atPath: candidateURL.path) {
            try fileManager.removeItem(at: candidateURL)
        }
    }

    struct StoredUserFISettings {
        let birthDate: Date?
        let targetGoal: Double?
        let monthlySIP: Double?
        let returnRate: Double?
        let inflationRate: Double?
        let safeWithdrawalRate: Double?
    }

    static func readUserFISettings(at url: URL) -> StoredUserFISettings? {
        var database: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE
        if sqlite3_open_v2(url.path, &database, flags, nil) != SQLITE_OK {
            sqlite3_close(database)
            database = nil
            guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
                sqlite3_close(database)
                return nil
            }
        }
        defer { sqlite3_close(database) }
        sqlite3_busy_timeout(database, 3000)
        ensureUserFIColumns(in: database)

        let sql = """
            SELECT ZBIRTHDATERAW, ZFIGOALRAW, ZFIMONTHLYSIPRAW, ZFIRETURNRATERAW, ZFIINFLATIONRATERAW, ZFISWRRAW
            FROM ZUSER
            ORDER BY Z_PK ASC
            LIMIT 1;
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &stmt, nil) == SQLITE_OK else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else {
            return nil
        }

        let rawBirthDate: String? = sqlite3_column_type(stmt, 0) == SQLITE_NULL
            ? nil
            : String(cString: sqlite3_column_text(stmt, 0))
        let parsedBirth = parseISODate(rawBirthDate)

        func optDouble(_ col: Int32) -> Double? {
            sqlite3_column_type(stmt, col) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, col)
        }

        return StoredUserFISettings(
            birthDate: parsedBirth,
            targetGoal: optDouble(1),
            monthlySIP: optDouble(2),
            returnRate: optDouble(3),
            inflationRate: optDouble(4),
            safeWithdrawalRate: optDouble(5)
        )
    }

    static func writeUserFISettings(
        at url: URL,
        birthDate: Date,
        targetGoal: Double,
        monthlySIP: Double,
        returnRate: Double,
        inflationRate: Double,
        safeWithdrawalRate: Double
    ) {
        var database: OpaquePointer?
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            sqlite3_close(database)
            return
        }
        defer { sqlite3_close(database) }
        sqlite3_busy_timeout(database, 3000)
        ensureUserFIColumns(in: database)

        var pkStmt: OpaquePointer?
        var userPk: Int64?
        if sqlite3_prepare_v2(database, "SELECT Z_PK FROM ZUSER ORDER BY Z_PK ASC LIMIT 1;", -1, &pkStmt, nil) == SQLITE_OK {
            if sqlite3_step(pkStmt) == SQLITE_ROW {
                userPk = sqlite3_column_int64(pkStmt, 0)
            }
        }
        sqlite3_finalize(pkStmt)

        guard let pk = userPk else { return }

        let updateSql = """
            UPDATE ZUSER
            SET ZBIRTHDATERAW = ?,
                ZFIGOALRAW = ?,
                ZFIMONTHLYSIPRAW = ?,
                ZFIRETURNRATERAW = ?,
                ZFIINFLATIONRATERAW = ?,
                ZFISWRRAW = ?
            WHERE Z_PK = ?;
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(database, updateSql, -1, &stmt, nil) == SQLITE_OK else {
            return
        }
        defer { sqlite3_finalize(stmt) }

        let isoDate = formatISODate(birthDate)
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(stmt, 1, isoDate, -1, transient)
        sqlite3_bind_double(stmt, 2, targetGoal)
        sqlite3_bind_double(stmt, 3, monthlySIP)
        sqlite3_bind_double(stmt, 4, returnRate)
        sqlite3_bind_double(stmt, 5, inflationRate)
        sqlite3_bind_double(stmt, 6, safeWithdrawalRate)
        sqlite3_bind_int64(stmt, 7, pk)
        sqlite3_step(stmt)
    }

    private static func ensureUserFIColumns(in database: OpaquePointer?) {
        var existingCols = Set<String>()
        var infoStmt: OpaquePointer?
        if sqlite3_prepare_v2(database, "PRAGMA table_info(ZUSER);", -1, &infoStmt, nil) == SQLITE_OK {
            while sqlite3_step(infoStmt) == SQLITE_ROW {
                if let cName = sqlite3_column_text(infoStmt, 1) {
                    existingCols.insert(String(cString: cName).uppercased())
                }
            }
        }
        sqlite3_finalize(infoStmt)
        guard !existingCols.isEmpty else { return }

        let columns: [(String, String)] = [
            ("ZBIRTHDATERAW", "VARCHAR"),
            ("ZFIGOALRAW", "FLOAT"),
            ("ZFIMONTHLYSIPRAW", "FLOAT"),
            ("ZFIRETURNRATERAW", "FLOAT"),
            ("ZFIINFLATIONRATERAW", "FLOAT"),
            ("ZFISWRRAW", "FLOAT")
        ]
        for (name, type) in columns where !existingCols.contains(name) {
            sqlite3_exec(database, "ALTER TABLE ZUSER ADD COLUMN \(name) \(type);", nil, nil, nil)
        }
    }

    private static func formatISODate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func parseISODate(_ raw: String?) -> Date? {
        guard let clean = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd", "dd-MM-yyyy", "yyyy/MM/dd", "dd/MM/yyyy"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: clean) {
                return date
            }
        }
        return nil
    }
    
    private static func walURL(for url: URL) -> URL {
        url.deletingPathExtension().appendingPathExtension("\(url.pathExtension)-wal")
    }
    
    private static func shmURL(for url: URL) -> URL {
        url.deletingPathExtension().appendingPathExtension("\(url.pathExtension)-shm")
    }
    
    private static func currentErrorMessage(for database: OpaquePointer?) -> String {
        guard let database else {
            return "Unknown SQLite error"
        }
        return String(cString: sqlite3_errmsg(database))
    }
    
    enum DatabaseError: LocalizedError {
        case openFailed(message: String)
        case checkpointFailed(message: String)
        
        var errorDescription: String? {
            switch self {
            case .openFailed(let message):
                return "Unable to open the SQLite database. \(message)"
            case .checkpointFailed(let message):
                return "Unable to checkpoint the SQLite database. \(message)"
            }
        }
    }
}
