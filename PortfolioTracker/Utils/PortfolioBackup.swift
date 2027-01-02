//
//  PortfolioBackup.swift
//  PortfolioTracker
//

import Foundation
import SwiftUI
import UIKit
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
    static var readableContentTypes: [UTType] { UTType.sqliteImportTypes }
    static var writableContentTypes: [UTType] { UTType.sqliteImportTypes }
    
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

    /// Creates a clean, standalone, single-file SQLite snapshot at `destinationURL`
    /// using SQLite's online backup API so WAL/SHM frames are merged consistently.
    static func createStandaloneBackup(from sourceURL: URL, to destinationURL: URL) throws {
        let fm = FileManager.default
        let dir = destinationURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        for stale in [destinationURL, walURL(for: destinationURL), shmURL(for: destinationURL)] where fm.fileExists(atPath: stale.path) {
            try fm.removeItem(at: stale)
        }

        var sourceDB: OpaquePointer?
        guard sqlite3_open_v2(sourceURL.path, &sourceDB, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            let msg = currentErrorMessage(for: sourceDB)
            sqlite3_close(sourceDB)
            throw DatabaseError.openFailed(message: msg)
        }
        defer { sqlite3_close(sourceDB) }
        sqlite3_busy_timeout(sourceDB, 5000)

        var destDB: OpaquePointer?
        guard sqlite3_open_v2(destinationURL.path, &destDB, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else {
            let msg = currentErrorMessage(for: destDB)
            sqlite3_close(destDB)
            throw DatabaseError.backupFailed(message: msg)
        }
        defer { sqlite3_close(destDB) }

        guard let backup = sqlite3_backup_init(destDB, "main", sourceDB, "main") else {
            throw DatabaseError.backupFailed(message: currentErrorMessage(for: destDB))
        }
        defer { sqlite3_backup_finish(backup) }

        let stepResult = sqlite3_backup_step(backup, -1)
        guard stepResult == SQLITE_DONE else {
            throw DatabaseError.backupFailed(message: currentErrorMessage(for: destDB))
        }
    }

    /// Safely replaces a user-selected external backup file (e.g., on iCloud Drive or On My iPhone)
    /// using security-scoped access and `NSFileCoordinator` with `.forReplacing`.
    static func overwriteExternalDatabase(at targetURL: URL, with data: Data) throws {
        let didStartAccess = targetURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                targetURL.stopAccessingSecurityScopedResource()
            }
        }

        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinatorError: NSError?
        var writeError: Error?

        coordinator.coordinate(writingItemAt: targetURL, options: .forReplacing, error: &coordinatorError) { coordinatedURL in
            do {
                do {
                    try data.write(to: coordinatedURL, options: .atomic)
                } catch {
                    // Single-file security scopes sometimes disallow creating sibling temp files for `.atomic`.
                    try data.write(to: coordinatedURL, options: [])
                }
            } catch {
                writeError = error
            }
        }

        if let coordinatorError {
            throw coordinatorError
        }
        if let writeError {
            throw writeError
        }
    }
    
    static func validateSQLiteDatabaseData(_ data: Data) throws {
        let sqliteHeader = Data("SQLite format 3\0".utf8)
        guard data.count >= 16, data.starts(with: sqliteHeader) else {
            throw DatabaseError.invalidFileFormat(
                message: "Invalid file format. The selected file is not a valid SQLite 3 database file."
            )
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("validate-\(UUID().uuidString).sqlite")
        defer {
            try? FileManager.default.removeItem(at: tempURL)
        }
        try data.write(to: tempURL, options: .atomic)

        var database: OpaquePointer?
        guard sqlite3_open_v2(tempURL.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            let msg = currentErrorMessage(for: database)
            sqlite3_close(database)
            throw DatabaseError.invalidFileFormat(message: "Unable to open database file: \(msg)")
        }
        defer { sqlite3_close(database) }

        var checkStmt: OpaquePointer?
        guard sqlite3_prepare_v2(database, "PRAGMA quick_check(1);", -1, &checkStmt, nil) == SQLITE_OK else {
            throw DatabaseError.invalidFileFormat(message: currentErrorMessage(for: database))
        }
        defer { sqlite3_finalize(checkStmt) }

        guard sqlite3_step(checkStmt) == SQLITE_ROW,
              let cStr = sqlite3_column_text(checkStmt, 0),
              String(cString: cStr).lowercased() == "ok" else {
            throw DatabaseError.invalidFileFormat(
                message: "The selected SQLite database failed integrity verification."
            )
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
        case backupFailed(message: String)
        case invalidFileFormat(message: String)
        
        var errorDescription: String? {
            switch self {
            case .openFailed(let message):
                return "Unable to open the SQLite database. \(message)"
            case .checkpointFailed(let message):
                return "Unable to checkpoint the SQLite database. \(message)"
            case .backupFailed(let message):
                return "Unable to create database backup snapshot. \(message)"
            case .invalidFileFormat(let message):
                return message
            }
        }
    }
}

enum DatabasePickerRequest: Identifiable, Equatable {
    case exportCopy(sourceURL: URL)
    case pickExistingToReplace

    var id: String {
        switch self {
        case .exportCopy(let url):
            return "export-\(url.path)"
        case .pickExistingToReplace:
            return "replace-existing"
        }
    }
}

/// Presents `UIDocumentPickerViewController` directly in copy mode (`asCopy: true`) for exporting
/// or in-place open mode (`asCopy: false`) for replacing an existing external backup file, bypassing
/// SwiftUI `.fileExporter`'s move/overwrite conflicts on iOS & Designed-for-iPad.
struct DatabaseDocumentPickerPresenter: UIViewControllerRepresentable {
    @Binding var request: DatabasePickerRequest?
    var onExportCompleted: (Result<URL, Error>) -> Void
    var onExistingFileSelected: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        controller.view.isUserInteractionEnabled = false
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        context.coordinator.parent = self
        guard let request else {
            context.coordinator.presentedRequestID = nil
            return
        }
        guard context.coordinator.presentedRequestID != request.id else { return }
        context.coordinator.presentedRequestID = request.id

        // Yield briefly so any dismissing Toolbar Menu finishes closing before presenting UIKit picker.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            guard self.request?.id == request.id else { return }
            let host = Self.topMostPresenter(from: uiViewController)
            guard host.presentedViewController == nil else {
                self.request = nil
                context.coordinator.presentedRequestID = nil
                return
            }

            let picker: UIDocumentPickerViewController
            switch request {
            case .exportCopy(let sourceURL):
                picker = UIDocumentPickerViewController(forExporting: [sourceURL], asCopy: true)
            case .pickExistingToReplace:
                picker = UIDocumentPickerViewController(forOpeningContentTypes: UTType.sqliteImportTypes, asCopy: false)
                picker.allowsMultipleSelection = false
            }
            picker.delegate = context.coordinator
            context.coordinator.activeMode = request
            host.present(picker, animated: true)
        }
    }

    private static func topMostPresenter(from controller: UIViewController) -> UIViewController {
        var current = controller.view.window?.rootViewController ?? controller
        while let next = current.presentedViewController {
            current = next
        }
        return current
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var parent: DatabaseDocumentPickerPresenter
        var presentedRequestID: String?
        var activeMode: DatabasePickerRequest?

        init(parent: DatabaseDocumentPickerPresenter) {
            self.parent = parent
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            let mode = activeMode
            reset()
            guard let url = urls.first else { return }
            switch mode {
            case .exportCopy:
                DispatchQueue.main.async {
                    self.parent.onExportCompleted(.success(url))
                }
            case .pickExistingToReplace:
                DispatchQueue.main.async {
                    self.parent.onExistingFileSelected(url)
                }
            case .none:
                break
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            reset()
        }

        private func reset() {
            activeMode = nil
            presentedRequestID = nil
            DispatchQueue.main.async {
                self.parent.request = nil
            }
        }
    }
}
