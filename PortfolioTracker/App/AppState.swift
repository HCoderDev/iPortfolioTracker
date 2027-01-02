//
//  AppState.swift
//  PortfolioTracker
//

import Foundation
import Combine
import SwiftData
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var modelContainer: ModelContainer
    @Published var isReloadingStore = false
    @Published var storeReloadID = UUID()
    
    @AppStorage("useClassicTabBarLayout") var useClassicTabBarLayout: Bool = false
    @AppStorage("colorSchemeOption") var colorSchemeOption: String = "system" // "system", "light", "dark"
    
    let storeURL: URL

    
    init(storeURL: URL? = nil, inMemory: Bool = false) {
        let resolvedURL = storeURL ?? Self.defaultStoreURL()
        self.storeURL = resolvedURL
        self.modelContainer = Self.makeContainer(at: resolvedURL, inMemory: inMemory)
        if !inMemory {
            syncFISettingsFromDatabase(backfillIfMissingInDb: true)
        }
    }
    
    static var preview: AppState {
        AppState(storeURL: FileManager.default.temporaryDirectory.appendingPathComponent("PortfolioTrackerPreview.sqlite"), inMemory: true)
    }
    
    func exportDatabaseSnapshotData() throws -> Data {
        let tempURL = try exportDatabaseSnapshotFile(suggestedFilename: "PortfolioTrackerBackup.db")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        return try Data(contentsOf: tempURL)
    }

    func exportDatabaseSnapshotFile(suggestedFilename: String) throws -> URL {
        ensureFISettingsPersistedToDatabase()
        try flushStoreToDisk()

        let fm = FileManager.default
        let exportsDir = fm.temporaryDirectory.appendingPathComponent("DatabaseExports", isDirectory: true)
        if fm.fileExists(atPath: exportsDir.path) {
            try? fm.removeItem(at: exportsDir)
        }
        try fm.createDirectory(at: exportsDir, withIntermediateDirectories: true, attributes: nil)

        let cleanName = suggestedFilename.hasSuffix(".db") ? suggestedFilename : "\(suggestedFilename).db"
        let destinationURL = exportsDir.appendingPathComponent(cleanName)
        try SQLiteDatabaseManager.createStandaloneBackup(from: storeURL, to: destinationURL)
        return destinationURL
    }

    func exportDatabaseDocument() throws -> SQLiteDatabaseDocument {
        SQLiteDatabaseDocument(data: try exportDatabaseSnapshotData())
    }
    
    func importDatabase(from sourceURL: URL) async throws {
        let shouldStopAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if shouldStopAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }
        
        let databaseData = try Data(contentsOf: sourceURL)
        try SQLiteDatabaseManager.validateSQLiteDatabaseData(databaseData)
        try flushStoreToDisk()
        
        let fm = FileManager.default
        let rollbackURL = fm.temporaryDirectory.appendingPathComponent("rollback-\(UUID().uuidString).db")
        let hasRollback = (try? SQLiteDatabaseManager.createStandaloneBackup(from: storeURL, to: rollbackURL)) != nil
        defer { try? fm.removeItem(at: rollbackURL) }
        
        isReloadingStore = true
        
        do {
            modelContainer = Self.makeContainer(at: storeURL, inMemory: true)
            try await Task.sleep(nanoseconds: 150_000_000)
            try SQLiteDatabaseManager.replaceDatabase(at: storeURL, with: databaseData)
            modelContainer = try Self.makeContainerThrowing(at: storeURL, inMemory: false)
            syncFISettingsFromDatabase(backfillIfMissingInDb: false)
            storeReloadID = UUID()
            isReloadingStore = false
        } catch {
            if hasRollback, let rollbackData = try? Data(contentsOf: rollbackURL) {
                try? SQLiteDatabaseManager.replaceDatabase(at: storeURL, with: rollbackData)
            }
            modelContainer = Self.makeContainer(at: storeURL, inMemory: false)
            syncFISettingsFromDatabase(backfillIfMissingInDb: false)
            storeReloadID = UUID()
            isReloadingStore = false
            throw error
        }
    }

    func saveFISettings(
        targetGoal: Double,
        birthDate: Date,
        monthlySIP: Double,
        returnRate: Double,
        inflationRate: Double,
        safeWithdrawalRate: Double
    ) {
        let defaults = UserDefaults.standard
        defaults.set(targetGoal, forKey: "fiTargetGoal")
        defaults.set(birthDate.timeIntervalSince1970, forKey: "fiBirthDateTimeInterval")
        defaults.set(monthlySIP, forKey: "fiMonthlySIP")
        defaults.set(returnRate, forKey: "fiReturnRate")
        defaults.set(inflationRate, forKey: "fiInflationRate")
        defaults.set(safeWithdrawalRate, forKey: "fiSafeWithdrawalRate")

        ensureUserExistsInStore()
        SQLiteDatabaseManager.writeUserFISettings(
            at: storeURL,
            birthDate: birthDate,
            targetGoal: targetGoal,
            monthlySIP: monthlySIP,
            returnRate: returnRate,
            inflationRate: inflationRate,
            safeWithdrawalRate: safeWithdrawalRate
        )
    }

    func syncFISettingsFromDatabase(backfillIfMissingInDb: Bool) {
        let defaults = UserDefaults.standard
        let stored = SQLiteDatabaseManager.readUserFISettings(at: storeURL)

        let hasAnyDbValue = stored?.birthDate != nil
            || stored?.targetGoal != nil
            || stored?.monthlySIP != nil
            || stored?.returnRate != nil
            || stored?.inflationRate != nil
            || stored?.safeWithdrawalRate != nil

        if let stored, hasAnyDbValue {
            if let birthDate = stored.birthDate {
                defaults.set(birthDate.timeIntervalSince1970, forKey: "fiBirthDateTimeInterval")
            }
            if let goal = stored.targetGoal, goal > 0 {
                defaults.set(goal, forKey: "fiTargetGoal")
            }
            if let sip = stored.monthlySIP, sip >= 0 {
                defaults.set(sip, forKey: "fiMonthlySIP")
            }
            if let ret = stored.returnRate, ret >= 0 {
                defaults.set(ret, forKey: "fiReturnRate")
            }
            if let inf = stored.inflationRate, inf >= 0 {
                defaults.set(inf, forKey: "fiInflationRate")
            }
            if let swr = stored.safeWithdrawalRate, swr > 0 {
                defaults.set(swr, forKey: "fiSafeWithdrawalRate")
            }
        } else if backfillIfMissingInDb, defaults.object(forKey: "fiBirthDateTimeInterval") != nil {
            ensureFISettingsPersistedToDatabase()
        }
    }

    private func ensureFISettingsPersistedToDatabase() {
        let stored = SQLiteDatabaseManager.readUserFISettings(at: storeURL)
        guard stored?.birthDate == nil else { return }

        let defaults = UserDefaults.standard
        let birthTs = defaults.object(forKey: "fiBirthDateTimeInterval") as? Double
            ?? FICalculator.defaultBirthDate.timeIntervalSince1970
        let targetGoal = defaults.object(forKey: "fiTargetGoal") as? Double ?? FICalculator.defaultTargetGoal
        let monthlySIP = defaults.object(forKey: "fiMonthlySIP") as? Double ?? FICalculator.defaultMonthlySIP
        let returnRate = defaults.object(forKey: "fiReturnRate") as? Double ?? FICalculator.defaultReturnRate
        let inflationRate = defaults.object(forKey: "fiInflationRate") as? Double ?? FICalculator.defaultInflationRate
        let swr = defaults.object(forKey: "fiSafeWithdrawalRate") as? Double ?? FICalculator.defaultSWR

        ensureUserExistsInStore()
        SQLiteDatabaseManager.writeUserFISettings(
            at: storeURL,
            birthDate: Date(timeIntervalSince1970: birthTs),
            targetGoal: targetGoal,
            monthlySIP: monthlySIP,
            returnRate: returnRate,
            inflationRate: inflationRate,
            safeWithdrawalRate: swr
        )
    }

    private func ensureUserExistsInStore() {
        let descriptor = FetchDescriptor<User>()
        let existing = (try? modelContainer.mainContext.fetch(descriptor)) ?? []
        if existing.isEmpty {
            modelContainer.mainContext.insert(User(username: "Portfolio User"))
            try? modelContainer.mainContext.save()
        }
    }
    
    private func flushStoreToDisk() throws {
        try modelContainer.mainContext.save()
        try SQLiteDatabaseManager.checkpointDatabase(at: storeURL)
    }
    
    private static func makeContainer(at url: URL, inMemory: Bool) -> ModelContainer {
        do {
            return try makeContainerThrowing(at: url, inMemory: inMemory)
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }

    private static func makeContainerThrowing(at url: URL, inMemory: Bool) throws -> ModelContainer {
        let schema = Schema(modelTypes)
        let configuration: ModelConfiguration
        
        if inMemory {
            configuration = ModelConfiguration(
                "PortfolioTracker",
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
        } else {
            let parentDirectory = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: parentDirectory, withIntermediateDirectories: true, attributes: nil)
            configuration = ModelConfiguration(
                "PortfolioTracker",
                schema: schema,
                url: url,
                cloudKitDatabase: .none
            )
        }
        
        return try ModelContainer(for: schema, configurations: [configuration])
    }
    
    private static func defaultStoreURL() -> URL {
        let baseDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let appDirectory = baseDirectory.appendingPathComponent("PortfolioTracker", isDirectory: true)
        return appDirectory.appendingPathComponent("portfolio_database.sqlite")
    }
    
    private static let modelTypes: [any PersistentModel.Type] = [
        User.self,
        Currency.self,
        Category.self,
        Asset.self,
        Broker.self,
        AssetTransaction.self,
        AssetNote.self,
        AppIdeaNote.self,
        SubCategory.self,
        StockValueAnalysis.self,
        StockDCFAnalysis.self,
        BuyDecisionHelper.self,
        AssetReminder.self,
        PortfolioSnapshot.self,
        CategorySnapshot.self,
        AssetSnapshot.self,
        BankInstitution.self,
        BankAccount.self,
        BankTransaction.self,
        FixedDeposit.self,
        FDInterestTransaction.self,
        FDMaturityInstruction.self,
        FDRenewalHistory.self,
        PassiveIncomeEntry.self,
        ExpenseCategory.self,
        ExpenseEntry.self,
        CreditCard.self,
        CreditCardTransaction.self,
    ]
}
