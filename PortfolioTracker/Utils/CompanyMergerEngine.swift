//
//  CompanyMergerEngine.swift
//  PortfolioTracker
//

import Foundation
import SwiftData

enum MergerTargetMode: String, CaseIterable, Identifiable {
    case existing = "Existing Asset"
    case createNew = "New Company"
    
    var id: String { rawValue }
}

enum FractionalShareHandling: String, CaseIterable, Identifiable {
    case keepExact = "Keep Exact"
    case roundDownCashInLieu = "Round Down + Cash"
    
    var id: String { rawValue }
}

struct CompanyMergerRequest {
    let sourceAsset: Asset
    let targetMode: MergerTargetMode
    let existingTargetAsset: Asset?
    
    // Used when targetMode == .createNew
    let newTargetName: String
    let newTargetTicker: String
    let newTargetPrice: Double
    let newTargetCategory: Category?
    
    let mergerDate: Date
    let sourceShares: Double
    let targetShares: Double
    
    let fractionalHandling: FractionalShareHandling
    let cashInLieuAmount: Double
    
    let migrateNotesAndReminders: Bool
    let addSourceAsAlias: Bool
    let appendAuditNoteToTransactions: Bool
    let createMergerSummaryNote: Bool
    let deleteSourceIfEmpty: Bool
}

struct CompanyMergerPreview {
    let ratio: Double
    let affectedTransactionsCount: Int
    let remainingSourceTransactionsCount: Int
    let sourceUnitsToMerge: Double
    let sourceCostBasisToMerge: Double
    let rawTargetUnitsReceived: Double
    let wholeTargetUnitsReceived: Double
    let fractionalRemainderUnits: Double
    let estimatedCashInLieu: Double
    let existingTargetUnits: Double
    let existingTargetCostBasis: Double
    let combinedTargetUnits: Double
    let combinedTargetCostBasis: Double
    let combinedAvgBuyPrice: Double
    let notesToMigrateCount: Int
    let remindersToMigrateCount: Int
    let sourceCurrencyCode: String
    let targetCurrencyCode: String
    let hasCurrencyMismatch: Bool
    let targetDisplayName: String
    let targetCMP: Double
}

struct CompanyMergerResult {
    let targetAsset: Asset
    let mergedTransactionsCount: Int
    let migratedNotesCount: Int
    let migratedRemindersCount: Int
    let sourceDeleted: Bool
    let cashInLieuRecorded: Double
    let summaryMessage: String
}

enum CompanyMergerError: LocalizedError {
    case invalidRatio
    case missingSourceOrTarget
    case sameSourceAndTarget
    case missingNewTargetName
    case noTransactionsToMerge
    
    var errorDescription: String? {
        switch self {
        case .invalidRatio:
            return "Source and target share counts must both be greater than zero."
        case .missingSourceOrTarget:
            return "Please select both a source company and a target company."
        case .sameSourceAndTarget:
            return "Source and target companies must be different."
        case .missingNewTargetName:
            return "Please enter a name for the new merged company."
        case .noTransactionsToMerge:
            return "The source company has no transactions on or before the merger date."
        }
    }
}

enum CompanyMergerEngine {
    /// End-of-day cutoff ensures same-day transactions are never accidentally skipped by picker timestamps.
    static func endOfDayCutoff(for date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: 23, minute: 59, second: 59, of: date) ?? date
    }
    
    static func buildPreview(request: CompanyMergerRequest) -> CompanyMergerPreview? {
        guard request.sourceShares > 0, request.targetShares > 0 else { return nil }
        let src = request.sourceAsset
        
        let targetDisplayName: String
        let targetCurrencyCode: String
        let targetCMP: Double
        let existingTargetUnits: Double
        let existingTargetCostBasis: Double
        
        switch request.targetMode {
        case .existing:
            guard let tgt = request.existingTargetAsset,
                  tgt.persistentModelID != src.persistentModelID else {
                return nil
            }
            targetDisplayName = tgt.name
            targetCurrencyCode = tgt.category?.currencyCode ?? "INR"
            targetCMP = tgt.currentPrice
            existingTargetUnits = PortfolioMetrics.totalUnits(for: tgt)
            existingTargetCostBasis = PortfolioMetrics.investedValue(for: tgt)
        case .createNew:
            let cleanName = request.newTargetName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty else { return nil }
            targetDisplayName = cleanName
            targetCurrencyCode = (request.newTargetCategory ?? src.category)?.currencyCode ?? "INR"
            targetCMP = max(0, request.newTargetPrice)
            existingTargetUnits = 0
            existingTargetCostBasis = 0
        }
        
        let ratio = request.targetShares / request.sourceShares
        let cutoff = endOfDayCutoff(for: request.mergerDate)
        
        let affectedTxs = src.transactions.filter { $0.date <= cutoff }
        let remainingTxs = src.transactions.filter { $0.date > cutoff }
        
        let sourceUnitsToMerge = max(0, PortfolioMetrics.totalUnits(for: affectedTxs))
        let sourceCostBasisToMerge = max(0, PortfolioMetrics.investedValue(for: src, asOf: cutoff))
        
        let rawTargetUnitsReceived = sourceUnitsToMerge * ratio
        let wholeTargetUnitsReceived = floor(rawTargetUnitsReceived + 0.0000001)
        let fractionalRemainderUnits = max(0, rawTargetUnitsReceived - wholeTargetUnitsReceived)
        
        let estimatedCashInLieu: Double
        let effectiveUnitsReceived: Double
        if request.fractionalHandling == .roundDownCashInLieu && fractionalRemainderUnits > 0.000001 {
            effectiveUnitsReceived = wholeTargetUnitsReceived
            estimatedCashInLieu = request.cashInLieuAmount > 0
                ? request.cashInLieuAmount
                : (fractionalRemainderUnits * targetCMP)
        } else {
            effectiveUnitsReceived = rawTargetUnitsReceived
            estimatedCashInLieu = 0
        }
        
        let combinedTargetUnits = existingTargetUnits + effectiveUnitsReceived
        let combinedTargetCostBasis = existingTargetCostBasis + sourceCostBasisToMerge
        let combinedAvgBuyPrice = combinedTargetUnits > 0 ? (combinedTargetCostBasis / combinedTargetUnits) : 0
        
        let sourceCurrencyCode = src.category?.currencyCode ?? "INR"
        
        return CompanyMergerPreview(
            ratio: ratio,
            affectedTransactionsCount: affectedTxs.count,
            remainingSourceTransactionsCount: remainingTxs.count,
            sourceUnitsToMerge: sourceUnitsToMerge,
            sourceCostBasisToMerge: sourceCostBasisToMerge,
            rawTargetUnitsReceived: rawTargetUnitsReceived,
            wholeTargetUnitsReceived: wholeTargetUnitsReceived,
            fractionalRemainderUnits: fractionalRemainderUnits,
            estimatedCashInLieu: estimatedCashInLieu,
            existingTargetUnits: existingTargetUnits,
            existingTargetCostBasis: existingTargetCostBasis,
            combinedTargetUnits: combinedTargetUnits,
            combinedTargetCostBasis: combinedTargetCostBasis,
            combinedAvgBuyPrice: combinedAvgBuyPrice,
            notesToMigrateCount: request.migrateNotesAndReminders ? src.notes.count : 0,
            remindersToMigrateCount: request.migrateNotesAndReminders ? src.reminders.count : 0,
            sourceCurrencyCode: sourceCurrencyCode,
            targetCurrencyCode: targetCurrencyCode,
            hasCurrencyMismatch: sourceCurrencyCode != targetCurrencyCode,
            targetDisplayName: targetDisplayName,
            targetCMP: targetCMP
        )
    }
    
    static func execute(request: CompanyMergerRequest, in modelContext: ModelContext) throws -> CompanyMergerResult {
        guard request.sourceShares > 0, request.targetShares > 0 else {
            throw CompanyMergerError.invalidRatio
        }
        
        let src = request.sourceAsset
        let cutoff = endOfDayCutoff(for: request.mergerDate)
        let affectedTxs = src.transactions.filter { $0.date <= cutoff }
        let remainingTxs = src.transactions.filter { $0.date > cutoff }
        
        guard !affectedTxs.isEmpty else {
            throw CompanyMergerError.noTransactionsToMerge
        }
        
        let targetAsset: Asset
        switch request.targetMode {
        case .existing:
            guard let existing = request.existingTargetAsset else {
                throw CompanyMergerError.missingSourceOrTarget
            }
            guard existing.persistentModelID != src.persistentModelID else {
                throw CompanyMergerError.sameSourceAndTarget
            }
            targetAsset = existing
        case .createNew:
            let cleanName = request.newTargetName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty else {
                throw CompanyMergerError.missingNewTargetName
            }
            let created = Asset(
                name: cleanName,
                currentPrice: max(0, request.newTargetPrice),
                category: request.newTargetCategory ?? src.category,
                ticker: request.newTargetTicker.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            )
            created.taxAssetType = src.taxAssetType
            created.taxCountry = src.taxCountry
            created.holdingType = src.holdingType
            created.subCategory = src.subCategory
            modelContext.insert(created)
            targetAsset = created
        }
        
        let ratio = request.targetShares / request.sourceShares
        let ratioText = String(format: "%.4g:%.4g", request.sourceShares, request.targetShares)
        let dateText = request.mergerDate.formatted(date: .abbreviated, time: .omitted)
        let sourceUnitsBeforeMerge = max(0, PortfolioMetrics.totalUnits(for: affectedTxs))
        let rawTargetUnitsReceived = sourceUnitsBeforeMerge * ratio
        let wholeTargetUnits = floor(rawTargetUnitsReceived + 0.0000001)
        let fractionalRemainder = max(0, rawTargetUnitsReceived - wholeTargetUnits)
        
        // 1. Move & scale transactions from source to target (preserving purchase dates & total cost basis)
        for tx in affectedTxs {
            tx.asset = targetAsset
            if tx.type != .dividend {
                tx.units *= ratio
                tx.pricePerUnit /= ratio
            }
            if request.appendAuditNoteToTransactions {
                let tag = "[Merged \(src.name) → \(targetAsset.name) @ \(ratioText) on \(dateText)]"
                if let existing = tx.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !existing.isEmpty {
                    if !existing.contains(tag) {
                        tx.notes = "\(existing) • \(tag)"
                    }
                } else {
                    tx.notes = tag
                }
            }
        }
        
        // 2. Optional fractional-share cash-in-lieu settlement
        var recordedCashInLieu = 0.0
        if request.fractionalHandling == .roundDownCashInLieu && fractionalRemainder > 0.000001 {
            let cashTotal = request.cashInLieuAmount > 0
                ? request.cashInLieuAmount
                : (fractionalRemainder * targetAsset.currentPrice)
            let salePricePerUnit = fractionalRemainder > 0 ? (cashTotal / fractionalRemainder) : targetAsset.currentPrice
            
            let cashInLieuTx = AssetTransaction(
                type: .sell,
                rawType: "SELL",
                units: fractionalRemainder,
                pricePerUnit: salePricePerUnit,
                date: request.mergerDate,
                notes: "Cash-in-lieu for fractional shares from \(src.name) → \(targetAsset.name) merger (\(ratioText))",
                createdAt: Date(),
                asset: targetAsset
            )
            modelContext.insert(cashInLieuTx)
            recordedCashInLieu = cashTotal
        }
        
        // 3. Migrate notes & reminders before potential source deletion
        var migratedNotesCount = 0
        var migratedRemindersCount = 0
        if request.migrateNotesAndReminders {
            let notesToMove = Array(src.notes)
            for note in notesToMove {
                note.asset = targetAsset
                migratedNotesCount += 1
            }
            
            let remindersToMove = Array(src.reminders)
            for reminder in remindersToMove {
                reminder.asset = targetAsset
                migratedRemindersCount += 1
            }
        }
        
        // 4. Preserve source name, ticker, and aliases on target for future CSV/statement imports
        if request.addSourceAsAlias {
            targetAsset.addAlias(src.name)
            if !src.ticker.isEmpty {
                targetAsset.addAlias(src.ticker)
            }
            for alias in src.aliases {
                targetAsset.addAlias(alias)
            }
        }
        
        // 5. Create merger audit summary note on target
        if request.createMergerSummaryNote {
            let finalUnitsText = request.fractionalHandling == .roundDownCashInLieu && fractionalRemainder > 0.000001
                ? String(format: "%.0f whole shares (cash-in-lieu: %.2f for %.4f fractional)", wholeTargetUnits, recordedCashInLieu, fractionalRemainder)
                : String(format: "%.4f shares", rawTargetUnitsReceived)
            
            let summaryNote = AssetNote(
                title: "Company Merger: \(src.name) → \(targetAsset.name)",
                noteDescription: """
                Merged \(src.name) into \(targetAsset.name) on \(dateText).
                • Swap Ratio: \(ratioText) (\(String(format: "%.4f", ratio))x)
                • Transactions Moved: \(affectedTxs.count)
                • Source Units Merged: \(String(format: "%.4f", sourceUnitsBeforeMerge))
                • Target Units Received: \(finalUnitsText)
                • Migrated Notes: \(migratedNotesCount), Reminders: \(migratedRemindersCount)
                """,
                date: request.mergerDate,
                createdAt: Date(),
                asset: targetAsset
            )
            modelContext.insert(summaryNote)
        }
        
        targetAsset.lastUpdatedDate = Date()
        
        // 6. Clean up or archive source asset
        var sourceDeleted = false
        if request.deleteSourceIfEmpty && remainingTxs.isEmpty {
            modelContext.delete(src)
            sourceDeleted = true
        } else if remainingTxs.isEmpty {
            src.isCompleted = true
        }
        
        try modelContext.save()
        
        let message = sourceDeleted
            ? "Merged \(src.name) into \(targetAsset.name) (\(affectedTxs.count) txs moved) and removed \(src.name)."
            : "Merged \(src.name) into \(targetAsset.name) (\(affectedTxs.count) txs moved)."
        
        return CompanyMergerResult(
            targetAsset: targetAsset,
            mergedTransactionsCount: affectedTxs.count,
            migratedNotesCount: migratedNotesCount,
            migratedRemindersCount: migratedRemindersCount,
            sourceDeleted: sourceDeleted,
            cashInLieuRecorded: recordedCashInLieu,
            summaryMessage: message
        )
    }
}
