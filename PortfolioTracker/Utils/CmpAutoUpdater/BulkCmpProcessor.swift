//
//  BulkCmpProcessor.swift
//  PortfolioTracker
//
//  Created by Antigravity on 12/11/26.
//

import Foundation
import SwiftData
import SwiftUI
import Combine

@MainActor
final class BulkCmpProcessor: ObservableObject {
    
    @Published var isRunning: Bool = false
    @Published var isFinished: Bool = false
    @Published var progress: BulkCmpProgress = BulkCmpProgress()
    @Published var items: [BulkCmpItem] = []
    @Published var selectedFilter: BulkCmpFilter = .all
    @Published var summaryMessage: String? = nil
    
    private var isCancelled: Bool = false
    private let dataService: CmpDataService
    
    enum BulkCmpFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case successful = "Successful"
        case failed = "Failed"
        case ignored = "Ignored"
        
        var id: String { rawValue }
    }
    
    init(dataService: CmpDataService = .shared) {
        self.dataService = dataService
    }
    
    var filteredItems: [BulkCmpItem] {
        switch selectedFilter {
        case .all:
            return items
        case .successful:
            return items.filter { $0.status == .success }
        case .failed:
            return items.filter { $0.status == .failed }
        case .ignored:
            return items.filter { $0.status == .ignored }
        }
    }
    
    var successfulCount: Int {
        items.filter { $0.status == .success }.count
    }
    
    var failedCount: Int {
        items.filter { $0.status == .failed }.count
    }
    
    var ignoredCount: Int {
        items.filter { $0.status == .ignored }.count
    }
    
    var selectedCount: Int {
        items.filter { $0.isSelected && $0.status == .success }.count
    }
    
    // MARK: - Start Bulk Processing
    
    func startBulkUpdate(for category: Category) async {
        guard !isRunning else { return }
        
        isRunning = true
        isFinished = false
        isCancelled = false
        summaryMessage = nil
        items.removeAll()
        
        let allAssets = category.assets.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        let config = category.cmpConfig
        
        var workingItems: [BulkCmpItem] = []
        var eligibleIndices: [Int] = []
        
        // Step 1: Identify eligible vs unconfigured vs unsupported assets
        for asset in allAssets {
            let symbol = asset.externalCmpSymbol.isEmpty ? asset.ticker : asset.externalCmpSymbol
            let cleanSymbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
            
            if !config.isEnabled {
                let item = BulkCmpItem(
                    asset: asset,
                    symbol: cleanSymbol,
                    existingPrice: asset.currentPrice,
                    status: .ignored,
                    errorMessage: "CMP Auto Update is disabled for category '\(category.name)'."
                )
                workingItems.append(item)
            } else if cleanSymbol.isEmpty {
                let item = BulkCmpItem(
                    asset: asset,
                    symbol: "",
                    existingPrice: asset.currentPrice,
                    status: .ignored,
                    errorMessage: "External CMP Symbol / Identifier is missing."
                )
                workingItems.append(item)
            } else {
                let item = BulkCmpItem(
                    asset: asset,
                    symbol: cleanSymbol,
                    existingPrice: asset.currentPrice,
                    status: .pending
                )
                workingItems.append(item)
                eligibleIndices.append(workingItems.count - 1)
            }
        }
        
        self.items = workingItems
        
        // Update initial progress
        let ignoredInitial = workingItems.filter { $0.status == .ignored }.count
        self.progress = BulkCmpProgress(
            total: workingItems.count,
            processed: ignoredInitial,
            successful: 0,
            failed: 0,
            ignored: ignoredInitial,
            currentAssetName: "",
            currentSymbol: "",
            statusText: "Starting sequential updates...",
            isCompleted: false,
            isCancelled: false
        )
        
        // Step 2: Sequential API Requests
        for idx in eligibleIndices {
            if isCancelled { break }
            
            let item = self.items[idx]
            item.status = .processing
            
            self.progress.currentAssetName = item.asset.name
            self.progress.currentSymbol = item.symbol
            self.progress.statusText = "Fetching latest CMP for \(item.asset.name) (\(item.symbol))..."
            
            // Execute request
            let result = await dataService.fetchCmp(config: config, symbol: item.symbol)
            
            if isCancelled { break }
            
            if result.isSuccess, let newPrice = result.price {
                item.retrievedPrice = newPrice
                item.currency = result.currency ?? category.currencyCode
                item.priceDate = result.priceDate
                item.priceDateString = result.priceDateString
                item.retrievedAt = result.retrievedAt
                item.status = .success
                item.isSelected = true
                item.errorMessage = nil
            } else {
                item.status = .failed
                item.isSelected = false
                item.errorMessage = result.errorMessage ?? "Failed to fetch price."
            }
            
            // Update progress
            self.progress.processed += 1
            if item.status == .success {
                self.progress.successful += 1
            } else {
                self.progress.failed += 1
            }
            
            // Subtle pause between sequential requests to be gentle on remote APIs
            try? await Task.sleep(nanoseconds: 150_000_000) // 150ms
        }
        
        self.progress.isCompleted = true
        self.progress.isCancelled = isCancelled
        self.progress.statusText = isCancelled ? "Operation cancelled by user." : "Completed CMP updates."
        self.isRunning = false
        self.isFinished = true
    }
    
    // MARK: - Cancellation
    
    func cancel() {
        guard isRunning else { return }
        isCancelled = true
        self.progress.statusText = "Cancelling..."
    }
    
    // MARK: - Selection Actions
    
    func selectAllSuccessful() {
        for item in items where item.status == .success {
            item.isSelected = true
        }
    }
    
    func deselectAll() {
        for item in items {
            item.isSelected = false
        }
    }
    
    func toggleItemSelection(_ item: BulkCmpItem) {
        guard item.status == .success else { return }
        item.isSelected.toggle()
    }
    
    // MARK: - Apply CMP to Database
    
    /// Applies either all successful items or only selected successful items.
    @discardableResult
    func applyResults(
        onlySelected: Bool,
        category: Category,
        modelContext: ModelContext
    ) -> (applied: Int, skipped: Int, failed: Int) {
        var appliedCount = 0
        var skippedCount = 0
        var failedCount = 0
        
        let targetItems = items.filter { item in
            guard item.status == .success, let _ = item.retrievedPrice else {
                return false
            }
            return onlySelected ? item.isSelected : true
        }
        
        for item in items {
            if targetItems.contains(where: { $0.id == item.id }) {
                guard let newPrice = item.retrievedPrice, newPrice > 0 else {
                    failedCount += 1
                    continue
                }
                
                // Only update CMP and price date fields!
                item.asset.currentPrice = newPrice
                if let pDate = item.priceDate {
                    item.asset.externalCmpDate = pDate
                }
                item.asset.cmpLastRetrievedAt = item.retrievedAt ?? Date()
                appliedCount += 1
            } else {
                skippedCount += 1
            }
        }
        
        if appliedCount > 0 {
            category.lastUpdatedDate = Date()
        }
        
        do {
            try modelContext.save()
            summaryMessage = "Successfully Updated: \(appliedCount) Assets\nSkipped: \(skippedCount) Assets\nFailed to Update: \(failedCount) Assets"
        } catch {
            summaryMessage = "Failed to save updates to database: \(error.localizedDescription)"
        }
        
        return (appliedCount, skippedCount, failedCount)
    }
}
