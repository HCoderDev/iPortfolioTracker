//
//  CategoryDetailView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

enum AssetSortOption: String, CaseIterable, Identifiable {
    case investedDesc = "Invested (High to Low)"
    case investedAsc = "Invested (Low to High)"
    case nameAsc = "Name (A to Z)"
    case nameDesc = "Name (Z to A)"
    case currentValueDesc = "Current Value (High to Low)"
    case gainLossDesc = "Gain / Loss (High to Low)"
    case xirrDesc = "Lifetime XIRR (High to Low)"
    
    var id: String { rawValue }
    var title: String { rawValue }
    
    var shortLabel: String {
        switch self {
        case .nameAsc: return "Name A-Z"
        case .nameDesc: return "Name Z-A"
        case .investedDesc: return "Invested ↓"
        case .investedAsc: return "Invested ↑"
        case .currentValueDesc: return "Value ↓"
        case .gainLossDesc: return "Gain/Loss ↓"
        case .xirrDesc: return "XIRR ↓"
        }
    }
    
    var systemImage: String {
        switch self {
        case .nameAsc: return "arrow.up"
        case .nameDesc: return "arrow.down"
        case .investedDesc: return "arrow.down.circle.fill"
        case .investedAsc: return "arrow.up.circle"
        case .currentValueDesc: return "chart.line.uptrend.xyaxis.circle.fill"
        case .gainLossDesc: return "arrow.up.right.circle.fill"
        case .xirrDesc: return "percent"
        }
    }
}

enum AssetGroupingMode: String, CaseIterable, Identifiable {
    case subcategory = "By Subcategory"
    case allAssets = "All Assets"
    
    var id: String { rawValue }
    var title: String { rawValue }
}

struct CategoryDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Currency.code) private var currencies: [Currency]
    @Query(sort: \Category.name) private var categories: [Category]
    let category: Category
    
    @State private var showDeleteConfirmation = false
    @State private var showSoldOff = false
    @State private var searchText = ""
    @State private var showManageSubCategories = false
    @State private var showAllocationSheet = false
    @State private var showAddAssetSheet = false
    @State private var showAddBankSheet = false
    @State private var assetToEdit: Asset?
    @State private var assetToDelete: Asset?
    @State private var selectedSubCategoryDrilldown: SubCategoryDrillDownSelection?
    @State private var selectedBrokerDrilldown: PortfolioMetrics.BrokerAllocationItem?
    @State private var showImportSheet = false
    @State private var importMode: ImportMode = .transactions
    @State private var selectedXirrMode: XirrMode = .lifetime
    @State private var showBulkCmpSheet = false
    @State private var showCmpConfigSheet = false
    @State private var showConfigureCmpFirstAlert = false
    @State private var sortOption: AssetSortOption = .investedDesc
    @State private var groupingMode: AssetGroupingMode = .subcategory
    
    private func sortAssets(_ list: [Asset]) -> [Asset] {
        let isConversionActive = category.currencyCode != "INR" && category.isConvertToInr
        let rate = PortfolioMetrics.currentInrExchangeRate(for: category, currencies: currencies)
        
        switch sortOption {
        case .nameAsc:
            return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .nameDesc:
            return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedDescending }
        case .investedDesc:
            let map = Dictionary(uniqueKeysWithValues: list.map { ($0.persistentModelID, isConversionActive ? PortfolioMetrics.investedValueInINR(for: $0, rate: rate) : PortfolioMetrics.investedValue(for: $0)) })
            return list.sorted { a, b in
                let v1 = map[a.persistentModelID] ?? 0.0
                let v2 = map[b.persistentModelID] ?? 0.0
                return v1 != v2 ? v1 > v2 : a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        case .investedAsc:
            let map = Dictionary(uniqueKeysWithValues: list.map { ($0.persistentModelID, isConversionActive ? PortfolioMetrics.investedValueInINR(for: $0, rate: rate) : PortfolioMetrics.investedValue(for: $0)) })
            return list.sorted { a, b in
                let v1 = map[a.persistentModelID] ?? 0.0
                let v2 = map[b.persistentModelID] ?? 0.0
                return v1 != v2 ? v1 < v2 : a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        case .currentValueDesc:
            let map = Dictionary(uniqueKeysWithValues: list.map { ($0.persistentModelID, isConversionActive ? PortfolioMetrics.currentValueInINR(for: $0, rate: rate) : PortfolioMetrics.currentValue(for: $0)) })
            return list.sorted { a, b in
                let v1 = map[a.persistentModelID] ?? 0.0
                let v2 = map[b.persistentModelID] ?? 0.0
                return v1 != v2 ? v1 > v2 : a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        case .gainLossDesc:
            let map = Dictionary(uniqueKeysWithValues: list.map { asset -> (PersistentIdentifier, Double) in
                let cur = isConversionActive ? PortfolioMetrics.currentValueInINR(for: asset, rate: rate) : PortfolioMetrics.currentValue(for: asset)
                let inv = isConversionActive ? PortfolioMetrics.investedValueInINR(for: asset, rate: rate) : PortfolioMetrics.investedValue(for: asset)
                return (asset.persistentModelID, cur - inv)
            })
            return list.sorted { a, b in
                let v1 = map[a.persistentModelID] ?? 0.0
                let v2 = map[b.persistentModelID] ?? 0.0
                return v1 != v2 ? v1 > v2 : a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        case .xirrDesc:
            let map = Dictionary(uniqueKeysWithValues: list.map { asset -> (PersistentIdentifier, Double) in
                let x = isConversionActive ? PortfolioMetrics.xirrInINR(for: asset, rate: rate, mode: .lifetime) : PortfolioMetrics.xirr(for: asset, mode: .lifetime)
                return (asset.persistentModelID, x ?? -Double.greatestFiniteMagnitude)
            })
            return list.sorted { a, b in
                let v1 = map[a.persistentModelID] ?? -Double.greatestFiniteMagnitude
                let v2 = map[b.persistentModelID] ?? -Double.greatestFiniteMagnitude
                return v1 != v2 ? v1 > v2 : a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
    }
    
    private var sortedFilteredActiveAssets: [Asset] {
        sortAssets(filteredActiveAssets)
    }
    
    private var sortedFilteredSoldOffAssets: [Asset] {
        sortAssets(filteredSoldOffAssets)
    }
    
    private var assetsBySubCategory: [(subCategory: SubCategory?, assets: [Asset])] {
        let active = sortedFilteredActiveAssets
        let isConversionActive = category.currencyCode != "INR" && category.isConvertToInr
        let rate = PortfolioMetrics.currentInrExchangeRate(for: category, currencies: currencies)
        var groups: [(subCategory: SubCategory?, assets: [Asset])] = []
        
        let sortedSubs = category.subCategories.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
        for subCat in sortedSubs {
            let subCatAssets = active.filter { $0.subCategory?.persistentModelID == subCat.persistentModelID }
            if !subCatAssets.isEmpty {
                groups.append((subCategory: subCat, assets: subCatAssets))
            }
        }
        
        let unassignedAssets = active.filter { $0.subCategory == nil }
        if !unassignedAssets.isEmpty {
            groups.append((subCategory: nil, assets: unassignedAssets))
        }
        
        if sortOption == .investedDesc || sortOption == .currentValueDesc {
            groups.sort { g1, g2 in
                let v1 = g1.assets.reduce(0.0) { $0 + (isConversionActive ? PortfolioMetrics.currentValueInINR(for: $1, rate: rate) : PortfolioMetrics.currentValue(for: $1)) }
                let v2 = g2.assets.reduce(0.0) { $0 + (isConversionActive ? PortfolioMetrics.currentValueInINR(for: $1, rate: rate) : PortfolioMetrics.currentValue(for: $1)) }
                return v1 > v2
            }
        }
        
        return groups
    }
    
    private var allAssets: [Asset] {
        category.assets
    }
    
    private var activeAssets: [Asset] {
        allAssets.filter { !PortfolioMetrics.isSoldOff($0) }
    }
    
    private var soldOffAssets: [Asset] {
        allAssets.filter { asset in
            PortfolioMetrics.isSoldOff(asset)
        }
    }
    
    private var filteredActiveAssets: [Asset] {
        if searchText.isEmpty { return activeAssets }
        return activeAssets.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }
    
    private var filteredSoldOffAssets: [Asset] {
        if searchText.isEmpty { return soldOffAssets }
        return soldOffAssets.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }
    
    private var summaryData: (invested: Double, currentValue: Double, unrealizedGL: Double, realizedPL: Double, totalPL: Double, xirr: Double?, lifetimeInvested: Double, lifetimeRetrieved: Double, lifetimeDividend: Double) {
        let isConversionActive = category.currencyCode != "INR" && category.isConvertToInr
        let rate = PortfolioMetrics.currentInrExchangeRate(for: category, currencies: currencies)
        
        var totalInvested = 0.0
        var totalCurrentValue = 0.0
        var totalRealizedPL = 0.0
        var totalLifetimeInvested = 0.0
        var totalLifetimeRetrieved = 0.0
        var totalLifetimeDividend = 0.0
        var allCashFlows: [CashFlow] = []
        
        for asset in allAssets {
            if isConversionActive {
                let currentValue = PortfolioMetrics.currentValueInINR(for: asset, rate: rate)
                let invested = PortfolioMetrics.investedValueInINR(for: asset, rate: rate)
                totalInvested += invested
                totalCurrentValue += currentValue
                
                if !asset.holdingType.isCashPosition {
                    let fifoResult = FifoCalculator.calculateInINR(transactions: asset.transactions, categoryExchangeRate: rate)
                    let div = PortfolioMetrics.lifetimeDividendInINR(for: asset, rate: rate)
                    totalRealizedPL += fifoResult.realizedProfitLoss
                    totalLifetimeInvested += fifoResult.lifetimeInvested
                    totalLifetimeRetrieved += fifoResult.lifetimeRetrieved
                    totalLifetimeDividend += div
                    allCashFlows.append(contentsOf: PortfolioMetrics.cashFlowsInINR(for: asset, rate: rate, mode: selectedXirrMode))
                }
            } else {
                let currentValue = PortfolioMetrics.currentValue(for: asset)
                let invested = PortfolioMetrics.investedValue(for: asset)
                totalInvested += invested
                totalCurrentValue += currentValue
                
                if !asset.holdingType.isCashPosition {
                    let fifoResult = FifoCalculator.calculate(transactions: asset.transactions)
                    let div = PortfolioMetrics.lifetimeDividend(for: asset)
                    totalRealizedPL += fifoResult.realizedProfitLoss
                    totalLifetimeInvested += fifoResult.lifetimeInvested
                    totalLifetimeRetrieved += fifoResult.lifetimeRetrieved
                    totalLifetimeDividend += div
                    allCashFlows.append(contentsOf: PortfolioMetrics.cashFlows(for: asset, mode: selectedXirrMode))
                }
            }
        }
        
        if category.isBankCategory {
            let activeBanks = category.bankAccounts.filter { $0.status != .archived }
            for bank in activeBanks {
                let bal = bank.currentBalance.doubleValue
                let fdVal = bank.totalActiveFDValue.doubleValue
                let fdPrin = bank.activeFixedDeposits.reduce(Decimal.zero) { $0 + $1.principalAmount }.doubleValue
                let bankInt = bank.passiveIncomeEntries.reduce(Decimal.zero) { $0 + $1.grossAmount }.doubleValue
                totalInvested += bal + fdPrin
                totalCurrentValue += bal + fdVal
                totalLifetimeDividend += bankInt
            }
        }
        
        let unrealizedGL = totalCurrentValue - totalInvested
        let totalPL = unrealizedGL + totalRealizedPL
        let xirr = XirrCalculator.calculateXirr(cashFlows: allCashFlows)
        return (totalInvested, totalCurrentValue, unrealizedGL, totalRealizedPL, totalPL, xirr, totalLifetimeInvested, totalLifetimeRetrieved, totalLifetimeDividend)
    }
    
    private var assetAllocation: [PieSlice] {
        let isConversionActive = category.currencyCode != "INR" && category.isConvertToInr
        let rate = PortfolioMetrics.currentInrExchangeRate(for: category, currencies: currencies)
        
        var slices = activeAssets.compactMap { asset -> PieSlice? in
            let value = isConversionActive ? PortfolioMetrics.currentValueInINR(for: asset, rate: rate) : PortfolioMetrics.currentValue(for: asset)
            return value > 0 ? PieSlice(label: asset.name, value: value) : nil
        }
        if category.isBankCategory {
            for bank in category.bankAccounts where bank.status != .archived {
                let total = (bank.currentBalance + bank.totalActiveFDValue).doubleValue
                if total > 0 {
                    slices.append(PieSlice(label: bank.displayTitle, value: total))
                }
            }
        }
        return slices.sorted(by: { $0.value > $1.value })
    }
    
    private var subCategoryAllocation: [PieSlice] {
        let isConversionActive = category.currencyCode != "INR" && category.isConvertToInr
        let rate = PortfolioMetrics.currentInrExchangeRate(for: category, currencies: currencies)
        let active = activeAssets
        var subCatValues: [String: Double] = [:]
        
        for asset in active {
            let value = isConversionActive ? PortfolioMetrics.currentValueInINR(for: asset, rate: rate) : PortfolioMetrics.currentValue(for: asset)
            if value > 0 {
                let name = asset.subCategory?.name ?? "Unassigned"
                subCatValues[name, default: 0.0] += value
            }
        }
        
        return subCatValues.map { PieSlice(label: $0.key, value: $0.value) }
            .sorted(by: { $0.value > $1.value })
    }
    
    private var brokerAllocationItems: [PortfolioMetrics.BrokerAllocationItem] {
        let isConversionActive = category.currencyCode != "INR" && category.isConvertToInr
        let rate = PortfolioMetrics.currentInrExchangeRate(for: category, currencies: currencies)
        return PortfolioMetrics.brokerAllocation(for: activeAssets, isConversionActive: isConversionActive, rate: rate)
    }
    
    private var brokerAllocationSlices: [PieSlice] {
        brokerAllocationItems.map { PieSlice(label: $0.brokerName, value: $0.totalValue) }
    }
    
    var body: some View {
        let data = summaryData
        let isConversionActive = category.currencyCode != "INR" && category.isConvertToInr
        let rate = PortfolioMetrics.currentInrExchangeRate(for: category, currencies: currencies)
        
        let convertBinding = Binding<Bool>(
            get: { category.isConvertToInr },
            set: { category.isConvertToInr = $0 }
        )
        
        let rateBinding = Binding<String>(
            get: {
                if let rateVal = category.lastInrExchangeRate {
                    return String(rateVal)
                }
                let derived = PortfolioMetrics.currentInrExchangeRate(for: category, currencies: currencies)
                return String(derived)
            },
            set: { newValue in
                category.lastInrExchangeRate = Double(newValue)
            }
        )
        
        ScrollView {
            LazyVStack(spacing: 16) {
                // Summary Card
                summaryCard(data: data)
                
                // CMP Auto Update Card (non-bank categories only)
                if !category.isBankCategory {
                    VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .foregroundStyle(category.cmpConfig.isEnabled ? AppTheme.gain : .secondary)
                        Text("CMP AUTO UPDATE")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if category.cmpConfig.isEnabled {
                            Text(category.cmpConfig.providerName.isEmpty ? "ENABLED" : category.cmpConfig.providerName.uppercased())
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(AppTheme.gain.opacity(0.15))
                                .foregroundStyle(AppTheme.gain)
                                .clipShape(Capsule())
                        } else {
                            Text("NOT CONFIGURED")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.secondary.opacity(0.15))
                                .foregroundStyle(.secondary)
                                .clipShape(Capsule())
                        }
                    }
                    
                    Text("Automatically retrieve and update latest market prices for all assets in '\(category.name)' using external market data APIs.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    
                    HStack(spacing: 10) {
                        Button {
                            if category.cmpConfig.isEnabled {
                                showBulkCmpSheet = true
                            } else {
                                showConfigureCmpFirstAlert = true
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                                Text("Bulk CMP Auto Update")
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(category.cmpConfig.isEnabled ? AppTheme.accent : Color.gray.opacity(0.2))
                            .foregroundStyle(category.cmpConfig.isEnabled ? .white : .secondary)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        
                        Button {
                            showCmpConfigSheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "slider.horizontal.3")
                                Text("Configure API")
                            }
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Color(.tertiarySystemFill))
                            .foregroundStyle(.primary)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
                .modifier(AppTheme.cardStyle())
                }
                
                // Passive Income Rules Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: "banknote.fill")
                            .foregroundStyle(AppTheme.profit)
                        Text("PASSIVE INCOME RULES")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(category.passiveTransactionTypes.count) Selected")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(AppTheme.profit.opacity(0.15))
                            .foregroundStyle(AppTheme.profit)
                            .clipShape(Capsule())
                    }
                    
                    Text("Select which transaction types count as Passive Income for assets in '\(category.name)':")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    
                    let availableTypes = category.allowedPassiveTransactionTypes()
                    
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(availableTypes, id: \.id) { item in
                            let isChecked = category.passiveTransactionTypes.contains(item.id)
                            Button {
                                var current = category.passiveTransactionTypes
                                if isChecked {
                                    current.remove(item.id)
                                } else {
                                    current.insert(item.id)
                                }
                                category.passiveTransactionTypes = current
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(isChecked ? AppTheme.profit : .secondary)
                                    Text(item.name)
                                        .font(.system(size: 11, weight: isChecked ? .bold : .regular))
                                        .foregroundStyle(isChecked ? .primary : .secondary)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(isChecked ? AppTheme.profit.opacity(0.08) : Color(.tertiarySystemGroupedBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(14)
                .modifier(AppTheme.cardStyle())

                // Convert to INR Card
                if category.currencyCode != "INR" {
                    VStack(spacing: 12) {
                        Toggle(isOn: convertBinding) {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.triangle.2.circlepath.currency")
                                    .foregroundStyle(AppTheme.accent)
                                Text("Convert to INR")
                                    .fontWeight(.semibold)
                            }
                        }
                        .tint(AppTheme.accent)
                        
                        if category.convertToInr ?? false {
                            Divider()
                            
                            HStack {
                                Text("Current INR Exchange Rate")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                TextField("Rate", text: rateBinding)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 100)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                    }
                    .padding()
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal)
                }
                
                let activeDisplayCurrency = isConversionActive ? "INR" : category.currencyCode
                
                // Asset Allocation Pie Chart / Table
                if !assetAllocation.isEmpty {
                    AllocationChartOrTableCard(
                        title: "Asset Allocation",
                        subtitle: "Individual asset distribution in \(category.name)",
                        slices: assetAllocation,
                        currencyCode: activeDisplayCurrency
                    )
                    .padding(.horizontal)
                }
                
                // Subcategory Pie Chart / Table (with Drilldown)
                if !category.subCategories.isEmpty && !subCategoryAllocation.isEmpty {
                    AllocationChartOrTableCard(
                        title: "Subcategory Allocation",
                        subtitle: "Distribution across subcategories",
                        slices: subCategoryAllocation,
                        currencyCode: activeDisplayCurrency,
                        hintText: "Tap a slice or row to view individual item contribution %",
                        onSelectSlice: { slice in
                            selectedSubCategoryDrilldown = SubCategoryDrillDownSelection(id: slice.label)
                        }
                    )
                    .padding(.horizontal)
                }
                
                // Broker Allocation Pie Chart / Table (with Drilldown)
                let brokerItems = brokerAllocationItems
                if !brokerItems.isEmpty && !category.isBankCategory {
                    AllocationChartOrTableCard(
                        title: "Broker Allocation",
                        subtitle: "Holdings & broker cash grouped by broker",
                        slices: brokerItems.map { PieSlice(label: $0.brokerName, value: $0.totalValue) },
                        currencyCode: activeDisplayCurrency,
                        hintText: "Tap a slice or row to view holdings with that broker",
                        onSelectSlice: { slice in
                            if let match = brokerItems.first(where: { $0.brokerName == slice.label }) {
                                selectedBrokerDrilldown = match
                            }
                        }
                    )
                    .padding(.horizontal)
                }
                
                if !allAssets.flatMap({ $0.transactions }).isEmpty {
                    TimelineChartView(assets: allAssets, currencyCode: isConversionActive ? "INR" : category.currencyCode)
                }
                
                // Holding Age Distribution Card (For unitized equity/MF assets)
                if !category.isBankCategory {
                    HoldingAgeDistributionCard(
                        assets: activeAssets,
                        title: "\(category.name) Holding Age Distribution",
                        currencyCode: category.currencyCode,
                        displayInINR: isConversionActive,
                        currentRate: rate
                    )
                    .padding(.horizontal)
                }
                
                // Dedicated Bank Accounts & Nested FDs/RDs Section (when category isBankCategory)
                if category.isBankCategory {
                    BankCategoryDetailSection(
                        category: category,
                        bankAccounts: category.bankAccounts,
                        searchText: searchText
                    )
                }
                
                // Assets Header with View Mode (Subcategory vs All Assets), Sort Menu, and Sold-Off Toggle
                if !category.isBankCategory || !allAssets.isEmpty {
                VStack(spacing: 10) {
                    HStack(alignment: .center) {
                        Text("Assets (\(activeAssets.count) active\(soldOffAssets.isEmpty ? "" : ", \(soldOffAssets.count) sold"))")
                            .font(.headline)
                        
                        Spacer()
                        
                        // Sort Menu (Always available in both view modes!)
                        Menu {
                            Picker("Sort By", selection: $sortOption) {
                                ForEach(AssetSortOption.allCases) { option in
                                    Label(option.title, systemImage: option.systemImage)
                                        .tag(option)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.arrow.down")
                                    .font(.caption2)
                                Text(sortOption.shortLabel)
                                    .font(.caption.weight(.semibold))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(.secondarySystemFill))
                            .foregroundStyle(AppTheme.accent)
                            .clipShape(Capsule())
                        }
                    }
                    
                    // Option to show subcategory based assets or simply list all assets
                    if !category.subCategories.isEmpty {
                        Picker("Asset Display", selection: $groupingMode) {
                            Text("By Subcategory").tag(AssetGroupingMode.subcategory)
                            Text("All Assets (\(sortedFilteredActiveAssets.count))").tag(AssetGroupingMode.allAssets)
                        }
                        .pickerStyle(.segmented)
                    }
                    
                    if !soldOffAssets.isEmpty {
                        Toggle("Show Sold-Off Assets", isOn: $showSoldOff)
                            .font(.subheadline)
                            .tint(AppTheme.accent)
                    }
                }
                .padding(.horizontal)
                
                if sortedFilteredActiveAssets.isEmpty && (!showSoldOff || sortedFilteredSoldOffAssets.isEmpty) {
                    if !searchText.isEmpty {
                        ContentUnavailableView.search(text: searchText)
                            .padding(.vertical, 32)
                    } else if activeAssets.isEmpty && !showSoldOff {
                        ContentUnavailableView(
                            "No Active Assets",
                            systemImage: "chart.bar",
                            description: Text(soldOffAssets.isEmpty
                                ? "No assets in this category yet."
                                : "All assets have been sold off. Toggle above to view.")
                        )
                        .padding(.vertical, 32)
                    }
                } else {
                    // Active assets: grouped by subcategory or simply list all assets
                    if category.subCategories.isEmpty || groupingMode == .allAssets {
                        ForEach(sortedFilteredActiveAssets) { asset in
                            NavigationLink(value: asset) {
                                CategoryAssetCardView(
                                    asset: asset,
                                    isConversionActive: isConversionActive,
                                    rate: rate,
                                    isIndividualEquity: category.isIndividualEquity ?? false,
                                    onEdit: { assetToEdit = asset },
                                    onDelete: { assetToDelete = asset }
                                )
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal)
                            .contextMenu {
                                Button {
                                    assetToEdit = asset
                                } label: {
                                    Label("Edit Asset", systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    assetToDelete = asset
                                } label: {
                                    Label("Delete Asset", systemImage: "trash")
                                }
                            }
                        }
                    } else {
                        ForEach(assetsBySubCategory, id: \.subCategory?.persistentModelID) { group in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(group.subCategory?.name ?? "Unassigned")
                                        .font(.subheadline)
                                        .fontWeight(.bold)
                                        .foregroundStyle(.secondary)
                                    
                                    Spacer()
                                    
                                    let groupValue = group.assets.reduce(0.0) { $0 + (isConversionActive ? PortfolioMetrics.currentValueInINR(for: $1, rate: rate) : PortfolioMetrics.currentValue(for: $1)) }
                                    let activeCode = isConversionActive ? "INR" : category.currencyCode
                                    let activeSymbol = activeCode == "INR" ? "₹" : (activeCode == "USD" ? "$" : "\(activeCode) ")
                                    Text("\(activeSymbol)\(groupValue.formattedCompact(currencyCode: activeCode))")
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                                .padding(.horizontal)
                                .padding(.top, 8)
                                
                                ForEach(group.assets) { asset in
                                    NavigationLink(value: asset) {
                                        CategoryAssetCardView(
                                            asset: asset,
                                            isConversionActive: isConversionActive,
                                            rate: rate,
                                            isIndividualEquity: category.isIndividualEquity ?? false,
                                            onEdit: { assetToEdit = asset },
                                            onDelete: { assetToDelete = asset }
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.horizontal)
                                    .contextMenu {
                                        Button {
                                            assetToEdit = asset
                                        } label: {
                                            Label("Edit Asset", systemImage: "pencil")
                                        }
                                        Button(role: .destructive) {
                                            assetToDelete = asset
                                        } label: {
                                            Label("Delete Asset", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                    }
                    
                    // Sold-off assets (shown conditionally)
                    if showSoldOff && !sortedFilteredSoldOffAssets.isEmpty {
                        HStack {
                            Text("Sold-Off Assets")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal)
                        .padding(.top, 4)
                        
                        ForEach(sortedFilteredSoldOffAssets) { asset in
                            NavigationLink(value: asset) {
                                SoldOffAssetCardView(
                                    asset: asset,
                                    isConversionActive: isConversionActive,
                                    rate: rate,
                                    onEdit: { assetToEdit = asset },
                                    onDelete: { assetToDelete = asset }
                                )
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal)
                            .contextMenu {
                                Button {
                                    assetToEdit = asset
                                } label: {
                                    Label("Edit Asset", systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    assetToDelete = asset
                                } label: {
                                    Label("Delete Asset", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                } // end if !category.isBankCategory || !allAssets.isEmpty
                
                Spacer(minLength: 32)
            }
            .padding(.vertical)
        }
        .navigationTitle(category.name)
        .searchable(text: $searchText, prompt: "Search Assets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 8) {
                    Menu {
                        Button {
                            if category.cmpConfig.isEnabled {
                                showBulkCmpSheet = true
                            } else {
                                showConfigureCmpFirstAlert = true
                            }
                        } label: {
                            Label("Bulk CMP Auto Update", systemImage: "arrow.triangle.2.circlepath")
                        }
                        
                        Button {
                            showCmpConfigSheet = true
                        } label: {
                            Label("CMP Provider Settings", systemImage: "slider.horizontal.3")
                        }
                        
                        Divider()
                        
                        Button {
                            importMode = .transactions
                            showImportSheet = true
                        } label: {
                            Label("Import Transactions (Excel/CSV)", systemImage: "doc.badge.plus")
                        }
                        
                        Button {
                            importMode = .dividends
                            showImportSheet = true
                        } label: {
                            Label("Import Dividends (Excel/CSV)", systemImage: "dollarsign.circle")
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }

                    Button {
                        showAllocationSheet = true
                    } label: {
                        Image(systemName: "chart.pie.fill")
                    }

                    Button {
                        if category.isBankCategory {
                            showAddBankSheet = true
                        } else {
                            showAddAssetSheet = true
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                    
                    Button {
                        showManageSubCategories = true
                    } label: {
                        Image(systemName: "tag.fill")
                    }
                    
                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }
        }
        .navigationDestination(for: Asset.self) { asset in
            AssetDetailView(asset: asset)
        }
        .confirmationDialog("Delete Category?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            Button("Delete Category", role: .destructive) {
                modelContext.delete(category)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will remove the category and its assets.")
        }
        .sheet(isPresented: $showAllocationSheet) {
            SubCategoryAllocationSheet(initialCategory: category)
        }
        .sheet(isPresented: $showManageSubCategories) {
            ManageSubCategoriesView(category: category)
        }
        .sheet(isPresented: $showAddAssetSheet) {
            AssetFormSheet(asset: nil, categories: categories, initialCategory: category)
        }
        .sheet(isPresented: $showAddBankSheet) {
            BankAccountFormSheet(accountToEdit: nil, defaultCategory: category)
        }
        .sheet(item: $assetToEdit) { asset in
            AssetFormSheet(asset: asset, categories: categories)
        }
        .sheet(isPresented: $showImportSheet) {
            FileImportWizardView(initialCategory: category, initialMode: importMode)
        }
        .sheet(isPresented: $showBulkCmpSheet) {
            BulkCmpUpdateSheet(category: category)
        }
        .sheet(isPresented: $showCmpConfigSheet) {
            CategoryCmpConfigSheet(category: category)
        }
        .alert("CMP Auto Update", isPresented: $showConfigureCmpFirstAlert) {
            Button("Configure Now") {
                showCmpConfigSheet = true
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("CMP Auto Update is not configured for '\(category.name)'. Please configure an API endpoint first.")
        }
        .confirmationDialog(
            "Delete \(assetToDelete?.name ?? "Asset")?",
            isPresented: Binding(
                get: { assetToDelete != nil },
                set: { if !$0 { assetToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Asset", role: .destructive) {
                if let target = assetToDelete {
                    modelContext.delete(target)
                    try? modelContext.save()
                    assetToDelete = nil
                }
            }
            Button("Cancel", role: .cancel) {
                assetToDelete = nil
            }
        } message: {
            Text("This will permanently remove '\(assetToDelete?.name ?? "this asset")' and all its transactions, notes, and reminders.")
        }
        .sheet(item: $selectedSubCategoryDrilldown) { selection in
            let isConv = category.currencyCode != "INR" && category.isConvertToInr
            let r = PortfolioMetrics.currentInrExchangeRate(for: category, currencies: currencies)
            SubCategoryDrillDownSheet(
                categoryName: category.name,
                subCategoryName: selection.name,
                assets: activeAssets.filter { ($0.subCategory?.name ?? "Unassigned") == selection.name },
                categoryTotalValue: data.currentValue,
                currencyCode: isConv ? "INR" : category.currencyCode,
                isConversionActive: isConv,
                rate: r
            )
        }
        .sheet(item: $selectedBrokerDrilldown) { item in
            let isConv = category.currencyCode != "INR" && category.isConvertToInr
            BrokerDrillDownSheet(
                categoryName: category.name,
                brokerItem: item,
                categoryTotalValue: data.currentValue,
                currencyCode: isConv ? "INR" : category.currencyCode
            )
        }
    }
    
    // MARK: - Summary Card
    
    @ViewBuilder
    private func summaryCard(data: (invested: Double, currentValue: Double, unrealizedGL: Double, realizedPL: Double, totalPL: Double, xirr: Double?, lifetimeInvested: Double, lifetimeRetrieved: Double, lifetimeDividend: Double)) -> some View {
        let isConversionActive = category.currencyCode != "INR" && category.isConvertToInr
        let activeCurrency = isConversionActive ? "INR" : category.currencyCode
        let activeSymbol = activeCurrency == "INR" ? "₹" : (activeCurrency == "USD" ? "$" : "\(activeCurrency) ")
        
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(category.name)
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                    Text("Currency: \(activeCurrency)")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
            }
            
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Invested")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    Text("\(activeSymbol)\(data.invested.formattedCompact(currencyCode: activeCurrency))")
                        .font(.headline)
                        .fontWeight(.bold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Current Value")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    Text("\(activeSymbol)\(data.currentValue.formattedCompact(currencyCode: activeCurrency))")
                        .font(.headline)
                        .fontWeight(.bold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(.white)
                }
            }
            
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Unrealized G/L")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    Text("\(activeSymbol)\(data.unrealizedGL.formattedCompact(currencyCode: activeCurrency))")
                        .font(.headline)
                        .fontWeight(.bold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(data.unrealizedGL >= 0 ? AppTheme.profit : AppTheme.loss)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Realized P/L")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    Text("\(activeSymbol)\(data.realizedPL.formattedCompact(currencyCode: activeCurrency))")
                        .font(.headline)
                        .fontWeight(.bold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(data.realizedPL >= 0 ? AppTheme.profit : AppTheme.loss)
                }
            }
            
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Total P/L")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    Text("\(activeSymbol)\(data.totalPL.formattedCompact(currencyCode: activeCurrency))")
                        .font(.headline)
                        .fontWeight(.bold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(data.totalPL >= 0 ? AppTheme.profit : AppTheme.loss)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Menu {
                        Picker("XIRR Mode", selection: $selectedXirrMode) {
                            ForEach(XirrMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(selectedXirrMode.shortTitle + " XIRR")
                                .font(.caption)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                        }
                        .foregroundStyle(.white.opacity(0.8))
                    }
                    Text(data.xirr != nil ? String(format: "%.2f%%", data.xirr!) : "N/A")
                        .font(.headline)
                        .fontWeight(.bold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(.white)
                }
            }
            
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Lifetime Invested")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    Text("\(activeSymbol)\(data.lifetimeInvested.formattedCompact(currencyCode: activeCurrency))")
                        .font(.headline)
                        .fontWeight(.bold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Lifetime Retrieved")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    Text("\(activeSymbol)\(data.lifetimeRetrieved.formattedCompact(currencyCode: activeCurrency))")
                        .font(.headline)
                        .fontWeight(.bold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(.white)
                }
            }
            
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Lifetime Dividends")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    Text("\(activeSymbol)\(data.lifetimeDividend.formattedCompact(currencyCode: activeCurrency))")
                        .font(.headline)
                        .fontWeight(.bold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(.orange)
                }
                Spacer()
            }
            
            let categoryTxs = allAssets.flatMap { $0.transactions }
            let counts = PortfolioMetrics.transactionCounts(for: categoryTxs)
            
            Divider()
                .background(.white.opacity(0.3))
            
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Trade Activity")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    Text(counts.rebalancedSellCount > 0
                         ? "\(counts.buyCount) Buy · \(counts.sellCount) Sell (\(counts.rebalancedSellCount) Rebal) · \(counts.dividendCount) Div"
                         : "\(counts.buyCount) Buy · \(counts.sellCount) Sell · \(counts.dividendCount) Div")
                        .font(.subheadline)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Hold Discipline")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    Text(counts.sellCount == 0 ? "100% BUY (0 Sales)" : String(format: "%.0f%% Buy Discipline", counts.buyPercentage))
                        .font(.caption)
                        .fontWeight(.bold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(counts.sellCount == 0 ? AppTheme.profit.opacity(0.3) : Color.orange.opacity(0.3))
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(AppTheme.heroGradient)
        )
        .padding(.horizontal)
    }
}

// MARK: - Category Asset Card (Active)

struct CategoryAssetCardView: View {
    let asset: Asset
    let isConversionActive: Bool
    let rate: Double
    let isIndividualEquity: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void
    
    private var fifoResult: FifoResult {
        FifoCalculator.calculate(transactions: asset.transactions)
    }
    
    private var totalUnits: Double {
        PortfolioMetrics.totalUnits(for: asset)
    }
    
    private var invested: Double {
        isConversionActive ? PortfolioMetrics.investedValueInINR(for: asset, rate: rate) : PortfolioMetrics.investedValue(for: asset)
    }
    
    private var currentValue: Double {
        isConversionActive ? PortfolioMetrics.currentValueInINR(for: asset, rate: rate) : PortfolioMetrics.currentValue(for: asset)
    }
    
    private var cmp: Double {
        isConversionActive ? asset.currentPrice * rate : asset.currentPrice
    }
    
    private var gainLoss: Double {
        currentValue - invested
    }
    
    private var returnPercentage: Double {
        invested > 0 ? (gainLoss / invested) * 100.0 : 0.0
    }
    
    private var averageBuyPrice: Double {
        totalUnits > 0 ? (invested / totalUnits) : 0.0
    }
    
    private var lifetimeXirr: Double? {
        if isConversionActive {
            return PortfolioMetrics.xirrInINR(for: asset, rate: rate, mode: .lifetime)
        } else {
            return PortfolioMetrics.xirr(for: asset, mode: .lifetime)
        }
    }
    
    private var cardCurrencyCode: String {
        isConversionActive ? "INR" : (asset.category?.currencyCode ?? "INR")
    }
    
    private var currencySymbol: String {
        cardCurrencyCode == "INR" ? "₹" : (cardCurrencyCode == "USD" ? "$" : "\(cardCurrencyCode) ")
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header: Name fitted to single line with full width, plus edit pencil
            HStack(alignment: .center, spacing: 8) {
                Text(asset.name)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.85)
                
                Spacer(minLength: 4)
                
                Button {
                    onEdit()
                } label: {
                    Image(systemName: "pencil.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(AppTheme.accent)
                }
                .buttonStyle(.plain)
                
                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Image(systemName: "trash.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(AppTheme.loss)
                }
                .buttonStyle(.plain)
            }
            
            // Sub-header: Institution / SubCategory + Recency Status
            HStack(spacing: 6) {
                if !asset.institutionName.isEmpty {
                    Text(asset.institutionName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                
                if let subCat = asset.subCategory?.name, !subCat.isEmpty {
                    Text(subCat)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(AppTheme.accentSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AppTheme.accentSecondary.opacity(0.12))
                        .clipShape(Capsule())
                }
                
                let status = PortfolioMetrics.recencyStatus(for: asset)
                HStack(spacing: 3) {
                    Circle()
                        .fill(status.color)
                        .frame(width: 5, height: 5)
                    Text(status.title)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(status.color)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(status.color.opacity(0.12))
                .clipShape(Capsule())
                
                Spacer()
            }
            
            if asset.holdingType.isNonUnitized {
                nonUnitizedCardDetails
            } else {
                unitizedCardDetails
            }
            
            AssetLastUpdatedBadge(asset: asset, prefix: "Updated:")
        }
        .padding(14)
        .background(Color(.systemGray6))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
    
    @ViewBuilder
    private var nonUnitizedCardDetails: some View {
        Divider()
            .padding(.vertical, 1)
        
        switch asset.holdingType {
        case .brokerCash:
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("BROKER CASH BALANCE")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                    Text("\(currencySymbol)\(currentValue.formattedCompact(currencyCode: cardCurrencyCode))")
                        .font(.headline)
                        .foregroundStyle(AppTheme.accent)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    if let broker = asset.broker, !broker.name.isEmpty {
                        Text(broker.name)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(AppTheme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AppTheme.accent.opacity(0.12))
                            .clipShape(Capsule())
                    }
                    Text("Cash (Net Worth Only)")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(AppTheme.profit)
                }
            }
            
        case .bankBalance:
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("CURRENT BALANCE")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                    Text("\(currencySymbol)\(currentValue.formattedCompact(currencyCode: cardCurrencyCode))")
                        .font(.headline)
                        .foregroundStyle(AppTheme.accent)
                }
                Spacer()
                Text("Liquid Cash")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(AppTheme.profit)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(AppTheme.profit.opacity(0.12))
                    .clipShape(Capsule())
            }
            
        case .fixedDeposit:
            VStack(spacing: 6) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("CURRENT VALUE")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                        Text("\(currencySymbol)\(currentValue.formattedCompact(currencyCode: cardCurrencyCode))")
                            .font(.headline)
                            .foregroundStyle(AppTheme.accent)
                    }
                    Spacer()
                    if asset.principalAmount > 0 {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("PRINCIPAL")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.secondary)
                            Text("\(currencySymbol)\(asset.principalAmount.formattedCompact(currencyCode: cardCurrencyCode))")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                }
                HStack {
                    if let mDate = asset.maturityDate {
                        Text("Matures: \(mDate.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Payout: \(asset.payoutFrequency.capitalized)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if asset.interestRate > 0 {
                        Text("Rate: \(asset.interestRate.formatted2)% p.a.")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.accent)
                    }
                }
                if asset.payoutFrequency != "cumulative" {
                    HStack {
                        Spacer()
                        Text("\(asset.payoutFrequency.capitalized) Payout")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.12))
                            .foregroundStyle(Color.blue)
                            .clipShape(Capsule())
                    }
                }
            }
            
        case .postOffice:
            VStack(spacing: 6) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("CURRENT VALUE")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                        Text("\(currencySymbol)\(currentValue.formattedCompact(currencyCode: cardCurrencyCode))")
                            .font(.headline)
                            .foregroundStyle(AppTheme.accent)
                    }
                    Spacer()
                    if asset.interestRate > 0 {
                        Text("Rate: \(asset.interestRate.formatted2)%")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.accent)
                    }
                }
                if let mDate = asset.maturityDate {
                    HStack {
                        Text("Maturity: \(mDate.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
            }
            
        case .epf:
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("ACCUMULATED BALANCE")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                    Text("\(currencySymbol)\(currentValue.formattedCompact(currencyCode: cardCurrencyCode))")
                        .font(.headline)
                        .foregroundStyle(AppTheme.accent)
                }
                Spacer()
                if asset.interestRate > 0 {
                    Text("Interest: \(asset.interestRate.formatted2)% p.a.")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                }
            }
            
        case .insuranceAnnuity:
            VStack(spacing: 6) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("CURRENT VALUE")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                        Text("\(currencySymbol)\(currentValue.formattedCompact(currencyCode: cardCurrencyCode))")
                            .font(.headline)
                            .foregroundStyle(AppTheme.accent)
                    }
                    Spacer()
                    if asset.premiumAmount > 0 {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("PREMIUM")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.secondary)
                            Text("\(currencySymbol)\(asset.premiumAmount.formattedCompact(currencyCode: cardCurrencyCode))/yr")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.accent)
                        }
                    }
                }
                HStack {
                    if !asset.policyNumber.isEmpty {
                        Text("Policy #: \(asset.policyNumber)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if asset.premiumTermYears > 0 {
                        Text("Term: \(asset.premiumTermYears) Yrs")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            
        case .investment:
            EmptyView()
        }
    }
    
    @ViewBuilder
    private var unitizedCardDetails: some View {
        Divider()
            .padding(.vertical, 1)
        
        // Row 1: Primary Values: Current Value & Total Gain/Loss with %
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text("CURRENT VALUE")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                Text("\(currencySymbol)\(currentValue.formattedCompact(currencyCode: cardCurrencyCode))")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                
                Text("Invested: \(currencySymbol)\(invested.formattedCompact(currencyCode: cardCurrencyCode))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 3) {
                Text("TOTAL GAIN / LOSS")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                
                Text("\(gainLoss >= 0 ? "+" : "")\(currencySymbol)\(gainLoss.formattedCompact(currencyCode: cardCurrencyCode))")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(gainLoss >= 0 ? AppTheme.profit : AppTheme.loss)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                
                Text(String(format: "%@%.2f%%", gainLoss >= 0 ? "+" : "", returnPercentage))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(gainLoss >= 0 ? AppTheme.profit : AppTheme.loss)
            }
        }
        
        Divider()
            .opacity(0.6)
            .padding(.vertical, 1)
        
        // Row 2: Secondary Metrics: Units, CMP, Avg Price & Lifetime XIRR
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text("Units: \(totalUnits.formatted2)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    
                    Text("·")
                        .font(.caption2)
                        .foregroundStyle(.secondary.opacity(0.5))
                    
                    Text("CMP: \(currencySymbol)\(cmp.formatted2)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                
                if totalUnits > 0 && invested > 0 {
                    Text("Avg: \(currencySymbol)\(averageBuyPrice.formatted2)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            
            Spacer()
            
            // Lifetime XIRR Badge
            VStack(alignment: .trailing, spacing: 2) {
                Text("LIFETIME XIRR")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
                
                if let xirr = lifetimeXirr {
                    Text(String(format: "%@%.2f%%", xirr >= 0 ? "+" : "", xirr))
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(xirr >= 0 ? AppTheme.profit : AppTheme.loss)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background((xirr >= 0 ? AppTheme.profit : AppTheme.loss).opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    Text("N/A")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        
        // Row 3: Trades and Hold Discipline
        let txCounts = PortfolioMetrics.transactionCounts(for: asset.transactions)
        HStack {
            Text("Trades: \(txCounts.buyCount) Buy · \(txCounts.sellCount) Sell\(txCounts.rebalancedSellCount > 0 ? " (\(txCounts.rebalancedSellCount) Rebal)" : "")")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer()
            Text(txCounts.sellCount == 0 ? "100% Held" : String(format: "%.0f%% Buy", txCounts.buyPercentage))
                .font(.system(size: 8, weight: .bold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(txCounts.sellCount == 0 ? AppTheme.profit.opacity(0.15) : Color.orange.opacity(0.15))
                .foregroundStyle(txCounts.sellCount == 0 ? AppTheme.profit : Color.orange)
                .clipShape(Capsule())
        }
        
        if isIndividualEquity {
            if let analysis = asset.valueAnalysis {
                Divider()
                    .padding(.vertical, 4)
                
                HStack {
                    // Intrinsic value
                    VStack(alignment: .leading, spacing: 2) {
                        Text("INTRINSIC VALUE")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.secondary)
                        let ivConverted = isConversionActive ? analysis.intrinsicValue * rate : analysis.intrinsicValue
                        Text("\(currencySymbol)\(ivConverted.formatted2)")
                            .font(.subheadline)
                            .fontWeight(.bold)
                    }
                    
                    Spacer()
                    
                    // Projected CAGR
                    VStack(alignment: .center, spacing: 2) {
                        Text("PROJ. CAGR")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.2f%%", analysis.overallProjectedCAGR * 100.0))
                            .font(.subheadline)
                            .fontWeight(.bold)
                            .foregroundStyle(analysis.overallProjectedCAGR >= 0.15 ? AppTheme.profit : AppTheme.accent)
                    }
                    
                    Spacer()
                    
                    // Undervalued / Overvalued Badge
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(analysis.isUndervalued ? "UNDERVALUED" : "OVERVALUED")
                            .font(.system(size: 8, weight: .black))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background((analysis.isUndervalued ? AppTheme.profit : AppTheme.loss).opacity(0.15))
                            .foregroundStyle(analysis.isUndervalued ? AppTheme.profit : AppTheme.loss)
                            .clipShape(Capsule())
                        
                        let margin = analysis.valuationMarginPercent * 100
                        Text(String(format: "%@%.1f%% Margin", margin >= 0 ? "+" : "", margin))
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(margin >= 0 ? AppTheme.profit : AppTheme.loss)
                    }
                }
            } else {
                Divider()
                    .padding(.vertical, 4)
                
                HStack {
                    Label("No Stock Analysis", systemImage: "chart.line.uptrend.xyaxis")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Tap to add")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(AppTheme.accent.opacity(0.1))
                        .clipShape(Capsule())
                }
            }
        }
    }
}

// MARK: - Sold-Off Asset Card

struct SoldOffAssetCardView: View {
    let asset: Asset
    let isConversionActive: Bool
    let rate: Double
    let onEdit: () -> Void
    let onDelete: () -> Void
    
    private var realizedProfitLoss: Double {
        if isConversionActive {
            return FifoCalculator.calculateInINR(transactions: asset.transactions, categoryExchangeRate: rate).realizedProfitLoss
        } else {
            return FifoCalculator.calculate(transactions: asset.transactions).realizedProfitLoss
        }
    }
    
    private var totalBoughtUnits: Double {
        asset.transactions.filter { $0.type == .buy }.reduce(0.0) { $0 + $1.units }
    }
    
    private var totalSoldUnits: Double {
        asset.transactions.filter { $0.type == .sell }.reduce(0.0) { $0 + $1.units }
    }
    
    private var lifetimeInvested: Double {
        isConversionActive ? PortfolioMetrics.lifetimeInvestedInINR(for: asset, rate: rate) : PortfolioMetrics.lifetimeInvested(for: asset)
    }
    
    private var lifetimeRetrieved: Double {
        isConversionActive ? PortfolioMetrics.lifetimeRetrievedInINR(for: asset, rate: rate) : PortfolioMetrics.lifetimeRetrieved(for: asset)
    }
    
    private var lifetimeXirr: Double? {
        if isConversionActive {
            return PortfolioMetrics.xirrInINR(for: asset, rate: rate, mode: .lifetime)
        } else {
            return PortfolioMetrics.xirr(for: asset, mode: .lifetime)
        }
    }
    
    private var cardCurrencyCode: String {
        isConversionActive ? "INR" : (asset.category?.currencyCode ?? "INR")
    }
    
    private var currencySymbol: String {
        cardCurrencyCode == "INR" ? "₹" : (cardCurrencyCode == "USD" ? "$" : "\(cardCurrencyCode) ")
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header: Name single line + Sold badge + Edit
            HStack(alignment: .center, spacing: 8) {
                Text(asset.name)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.85)
                
                Spacer(minLength: 4)
                
                Text("SOLD")
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule()
                            .fill(AppTheme.warning)
                    )
                
                Button {
                    onEdit()
                } label: {
                    Image(systemName: "pencil.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(AppTheme.accent)
                }
                .buttonStyle(.plain)
                
                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Image(systemName: "trash.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(AppTheme.loss)
                }
                .buttonStyle(.plain)
            }
            
            if !asset.institutionName.isEmpty {
                Text(asset.institutionName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            
            Divider()
                .padding(.vertical, 1)
            
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("REALIZED P/L")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                    Text("\(currencySymbol)\(realizedProfitLoss.formattedCompact(currencyCode: cardCurrencyCode))")
                        .font(.headline)
                        .fontWeight(.bold)
                        .foregroundStyle(realizedProfitLoss >= 0 ? AppTheme.profit : AppTheme.loss)
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 2) {
                    Text("LIFETIME XIRR")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                    if let xirr = lifetimeXirr {
                        Text(String(format: "%@%.2f%%", xirr >= 0 ? "+" : "", xirr))
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(xirr >= 0 ? AppTheme.profit : AppTheme.loss)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background((xirr >= 0 ? AppTheme.profit : AppTheme.loss).opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    } else {
                        Text("N/A")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            
            HStack {
                Text("Invested: \(currencySymbol)\(lifetimeInvested.formattedCompact(currencyCode: cardCurrencyCode))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Retrieved: \(currencySymbol)\(lifetimeRetrieved.formattedCompact(currencyCode: cardCurrencyCode))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            
            if !asset.holdingType.isNonUnitized {
                HStack {
                    Text("Bought: \(totalBoughtUnits.formatted2) units")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Sold: \(totalSoldUnits.formatted2) units")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            
            AssetLastUpdatedBadge(asset: asset, prefix: "Updated:")
        }
        .padding(14)
        .background(Color(.systemGray6).opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(AppTheme.warning.opacity(0.3), lineWidth: 1)
        )
    }
}

// MARK: - Subcategory & Broker Drilldown Sheets

private struct SubCategoryDrillDownSelection: Identifiable {
    let id: String
    var name: String { id }
}

private struct SubCategoryDrillDownSheet: View {
    @Environment(\.dismiss) private var dismiss
    
    let categoryName: String
    let subCategoryName: String
    let assets: [Asset]
    let categoryTotalValue: Double
    let currencyCode: String
    let isConversionActive: Bool
    let rate: Double
    
    private var items: [(asset: Asset, value: Double)] {
        assets.compactMap { asset in
            let val = isConversionActive
                ? PortfolioMetrics.currentValueInINR(for: asset, rate: rate)
                : PortfolioMetrics.currentValue(for: asset)
            return val > 0 ? (asset, val) : nil
        }.sorted { $0.value > $1.value }
    }
    
    private var subCategoryTotal: Double {
        items.reduce(0.0) { $0 + $1.value }
    }
    
    private var subCategoryCategoryPct: Double {
        categoryTotalValue > 0 ? (subCategoryTotal / categoryTotalValue) * 100.0 : 0.0
    }
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(categoryName.uppercased()) · SUBCATEGORY")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline) {
                            Text(subCategoryTotal.formattedCurrencyCompact(currencyCode: currencyCode))
                                .font(.title.bold())
                                .foregroundStyle(AppTheme.accent)
                            Spacer()
                            Text(String(format: "%.1f%% of %@", subCategoryCategoryPct, categoryName))
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(AppTheme.accent.opacity(0.12))
                                .foregroundStyle(AppTheme.accent)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(16)
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    
                    AllocationChartOrTableCard(
                        title: "\(subCategoryName) Breakdown",
                        subtitle: "Contribution within \(subCategoryName)",
                        slices: items.map { PieSlice(label: $0.asset.name, value: $0.value) },
                        currencyCode: currencyCode
                    )
                    
                    VStack(alignment: .leading, spacing: 10) {
                        Text("INDIVIDUAL ITEMS (\(items.count))")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                        
                        ForEach(items, id: \.asset.persistentModelID) { entry in
                            let subPct = subCategoryTotal > 0 ? (entry.value / subCategoryTotal) * 100.0 : 0.0
                            let catPct = categoryTotalValue > 0 ? (entry.value / categoryTotalValue) * 100.0 : 0.0
                            
                            NavigationLink(destination: AssetDetailView(asset: entry.asset)) {
                                VStack(spacing: 8) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(entry.asset.name)
                                                .font(.subheadline.weight(.bold))
                                                .foregroundStyle(.primary)
                                            Text(String(format: "%.1f%% of %@", catPct, categoryName))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 2) {
                                            Text(entry.value.formattedCurrencyCompact(currencyCode: currencyCode))
                                                .font(.subheadline.monospacedDigit().weight(.bold))
                                                .foregroundStyle(.primary)
                                            Text(String(format: "%.1f%% of %@", subPct, subCategoryName))
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(AppTheme.accent)
                                        }
                                    }
                                    
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.secondary.opacity(0.14))
                                            Capsule()
                                                .fill(AppTheme.accent)
                                                .frame(width: max(4, geo.size.width * CGFloat(min(100, max(0, subPct)) / 100.0)))
                                        }
                                    }
                                    .frame(height: 5)
                                }
                                .padding(12)
                                .background(Color(.systemGray6))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle(subCategoryName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct BrokerDrillDownSheet: View {
    @Environment(\.dismiss) private var dismiss
    
    let categoryName: String
    let brokerItem: PortfolioMetrics.BrokerAllocationItem
    let categoryTotalValue: Double
    let currencyCode: String
    
    private var brokerCategoryPct: Double {
        categoryTotalValue > 0 ? (brokerItem.totalValue / categoryTotalValue) * 100.0 : 0.0
    }
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(categoryName.uppercased()) · BROKER")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline) {
                            Text(brokerItem.totalValue.formattedCurrencyCompact(currencyCode: currencyCode))
                                .font(.title.bold())
                                .foregroundStyle(AppTheme.accent)
                            Spacer()
                            Text(String(format: "%.1f%% of %@", brokerCategoryPct, categoryName))
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(AppTheme.accent.opacity(0.12))
                                .foregroundStyle(AppTheme.accent)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(16)
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    
                    AllocationChartOrTableCard(
                        title: "\(brokerItem.brokerName) Holdings",
                        subtitle: "Share within \(brokerItem.brokerName)",
                        slices: brokerItem.assets.map { PieSlice(label: $0.asset.name, value: $0.value) },
                        currencyCode: currencyCode
                    )
                    
                    VStack(alignment: .leading, spacing: 10) {
                        Text("HOLDINGS & CASH (\(brokerItem.assets.count))")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                        
                        ForEach(brokerItem.assets) { item in
                            let brokerPct = brokerItem.totalValue > 0 ? (item.value / brokerItem.totalValue) * 100.0 : 0.0
                            NavigationLink(destination: AssetDetailView(asset: item.asset)) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.asset.name)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(.primary)
                                        Text(item.asset.holdingType.displayName)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(item.value.formattedCurrencyCompact(currencyCode: currencyCode))
                                            .font(.subheadline.monospacedDigit().weight(.bold))
                                            .foregroundStyle(.primary)
                                        Text(String(format: "%.1f%% of %@", brokerPct, brokerItem.brokerName))
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(AppTheme.accent)
                                    }
                                }
                                .padding(12)
                                .background(Color(.systemGray6))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle(brokerItem.brokerName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
