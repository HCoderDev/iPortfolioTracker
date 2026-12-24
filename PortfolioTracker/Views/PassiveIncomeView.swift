//
//  PassiveIncomeView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct PassiveIncomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Category.name) private var categories: [Category]
    @Query private var transactions: [AssetTransaction]
    @Query(sort: \Currency.code) private var currencies: [Currency]
    @Query(sort: \PassiveIncomeEntry.creditDate, order: .reverse) private var bankIncomeEntries: [PassiveIncomeEntry]
    
    enum PeriodType: String, CaseIterable, Identifiable {
        case monthly = "Monthly"
        case yearly = "Yearly"
        case lifetime = "Lifetime"
        case custom = "Custom"
        var id: String { self.rawValue }
    }
    
    enum IncomeTypeFilter: String, CaseIterable, Identifiable {
        case all = "All Types"
        case dividends = "Dividends"
        case interest = "Interest"
        case benefits = "Coupons & Benefits"
        var id: String { self.rawValue }
    }
    
    @State private var selectedPeriodType: PeriodType = .monthly
    @State private var selectedYear: Int = Calendar.current.component(.year, from: Date())
    @State private var selectedMonth: Int = Calendar.current.component(.month, from: Date())
    @State private var customStartDate: Date = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    @State private var customEndDate: Date = Date()
    @State private var selectedIncomeFilter: IncomeTypeFilter = .all
    @State private var displayInINR: Bool = true
    @State private var searchText: String = ""
    @State private var expandedCategories: Set<PersistentIdentifier> = []
    @State private var showLogIncomeSheet: Bool = false
    @State private var showCategoryRulesSheet: Bool = false
    
    // Persisted Global & Banking Passive Income Type Filters
    @AppStorage(PassiveIncomePreferences.Keys.includeDividends) private var includeDividends: Bool = true
    @AppStorage(PassiveIncomePreferences.Keys.includeInterest) private var includeInterest: Bool = true
    @AppStorage(PassiveIncomePreferences.Keys.includeEpfIncome) private var includeEpfIncome: Bool = true
    @AppStorage(PassiveIncomePreferences.Keys.includeBenefitsAndOther) private var includeBenefitsAndOther: Bool = true
    @AppStorage(PassiveIncomePreferences.Keys.includeBankSavingsInterest) private var includeBankSavingsInterest: Bool = true
    @AppStorage(PassiveIncomePreferences.Keys.includeBankPeriodicFdInterest) private var includeBankPeriodicFdInterest: Bool = true
    @AppStorage(PassiveIncomePreferences.Keys.includeBankMaturityFdInterest) private var includeBankMaturityFdInterest: Bool = true
    
    private var ignoredRuleLabels: [String] {
        var items: [String] = []
        if !includeDividends { items.append("Dividends") }
        if !includeInterest { items.append("Interest") }
        if !includeEpfIncome { items.append("EPF Payouts") }
        if !includeBenefitsAndOther { items.append("Coupons & Benefits") }
        if !includeBankSavingsInterest { items.append("Bank Savings Int.") }
        if !includeBankPeriodicFdInterest { items.append("Periodic FD Int.") }
        if !includeBankMaturityFdInterest { items.append("Maturity FD Int.") }
        for cat in categories where !cat.isBankCategory || !cat.assets.isEmpty {
            let allowed = cat.allowedPassiveTransactionTypes(includeExistingTransactions: false)
            let active = cat.passiveTransactionTypes
            if active.isEmpty {
                items.append(cat.name)
            } else if active.count < allowed.count {
                items.append("\(cat.name) (Partial)")
            }
        }
        return items
    }
    
    // Currency exchange rate converter helper
    private func transactionRate(for tx: AssetTransaction, categoryRateCache: inout [PersistentIdentifier: Double]) -> Double {
        guard displayInINR else { return 1.0 }
        guard let cat = tx.asset?.category else { return 1.0 }
        if cat.currencyCode == "INR" { return 1.0 }
        if let txRate = tx.inrExchangeRate { return txRate }
        let catId = cat.persistentModelID
        if let cached = categoryRateCache[catId] { return cached }
        let resolved = PortfolioMetrics.currentInrExchangeRate(for: cat, currencies: currencies)
        categoryRateCache[catId] = resolved
        return resolved
    }
    
    // Check if a transaction is passive income based on the Asset Category's configured passive rules
    private func isPassiveIncome(_ tx: AssetTransaction) -> Bool {
        if tx.rawTypeRaw == nil && tx.type != .dividend {
            return false
        }
        let raw = tx.rawType.uppercased()
        if raw == "BUY" || raw == "SELL" || raw == "DEPOSIT" || raw == "WITHDRAWAL" ||
           raw == "MATURITY" || raw == "SURRENDER" || raw == "PREMIUM" ||
           raw.contains("EMPLOYER") || raw.contains("EMPLOYEE") || raw.contains("CONTRIBUTION") {
            return false
        }
        if tx.asset?.holdingType == .bankBalance {
            return raw.contains("INTEREST") && PassiveIncomePreferences.isTransactionTypeAllowed(tx)
        }
        if tx.asset?.holdingType.isNonUnitized == true && tx.config.closesAsset {
            // Principal maturity payouts are non-income capital returns
            return false
        }
        guard PassiveIncomePreferences.isTransactionTypeAllowed(tx) else {
            return false
        }
        guard let category = tx.asset?.category else {
            if raw.contains("DIVIDEND") || raw.contains("INTEREST") || raw.contains("COUPON") ||
                raw.contains("BONUS") || raw.contains("SURVIVAL") || raw.contains("RENT") ||
                raw.contains("ROYALTY") || tx.type == .dividend {
                return true
            }
            return false
        }
        return category.isPassiveTransactionType(raw) || (tx.type == .dividend && category.isPassiveTransactionType("DIVIDEND"))
    }
    
    // Categorize passive income type for filtering
    private func incomeCategoryGroup(for tx: AssetTransaction) -> IncomeTypeFilter {
        let raw = tx.rawType.uppercased()
        if raw.contains("DIVIDEND") || tx.type == .dividend {
            return .dividends
        } else if raw.contains("INTEREST") {
            return .interest
        } else if raw.contains("COUPON") || raw.contains("BONUS") || raw.contains("SURVIVAL_BENEFIT") {
            return .benefits
        }
        return .dividends
    }
    
    // Calculate total income amount for a given transaction in display currency
    private func incomeAmount(for tx: AssetTransaction, categoryRateCache: inout [PersistentIdentifier: Double]) -> Double {
        let rawAmount = (tx.units > 0 && tx.type == .dividend && tx.config.isUnitBased) ? (tx.units * tx.pricePerUnit) : tx.amount
        return rawAmount * transactionRate(for: tx, categoryRateCache: &categoryRateCache)
    }
    
    private static let monthSymbols: [String] = DateFormatter().monthSymbols
    private static let shortMonthSymbols: [String] = DateFormatter().shortMonthSymbols
    
    private var currentYear: Int {
        Calendar.current.component(.year, from: Date())
    }
    
    var months: [Int] { Array(1...12) }
    
    func monthName(for number: Int) -> String {
        let idx = number - 1
        guard idx >= 0 && idx < Self.monthSymbols.count else { return "" }
        return Self.monthSymbols[idx]
    }
    
    func monthAbbrev(_ month: Int) -> String {
        let idx = month - 1
        guard idx >= 0 && idx < Self.shortMonthSymbols.count else { return "" }
        return Self.shortMonthSymbols[idx]
    }
    
    // MARK: - Data Models for Income Flow Matrix
    
    struct FlowItem: Identifiable {
        let id: String
        let name: String
        let totalIncome: Double
        let count: Int
        let dividendAmount: Double
        let interestAmount: Double
        let otherAmount: Double
    }
    
    struct CategoryIncomeFlow: Identifiable {
        let id: PersistentIdentifier
        let category: Category
        let totalIncome: Double
        let count: Int
        let dividendAmount: Double
        let interestAmount: Double
        let otherAmount: Double
        let assetFlows: [FlowItem]
    }
    
    struct YearlyIncomeRow: Identifiable {
        let id: PersistentIdentifier
        let name: String
        let currencyCode: String
        let monthlyIncome: [Int: Double]
        let monthlyCounts: [Int: Int]
        let yearTotal: Double
        let yearCount: Int
        let assetRows: [YearlyAssetIncomeRow]
    }
    
    struct YearlyAssetIncomeRow: Identifiable {
        let id: String
        let name: String
        let monthlyIncome: [Int: Double]
        let monthlyCounts: [Int: Int]
        let yearTotal: Double
        let yearCount: Int
    }
    
    struct LifetimeIncomeRow: Identifiable {
        let id: PersistentIdentifier
        let name: String
        let currencyCode: String
        let yearlyIncome: [Int: Double]
        let yearlyCounts: [Int: Int]
        let overallTotal: Double
        let overallCount: Int
        let assetRows: [LifetimeAssetIncomeRow]
    }
    
    struct LifetimeAssetIncomeRow: Identifiable {
        let id: String
        let name: String
        let yearlyIncome: [Int: Double]
        let yearlyCounts: [Int: Int]
        let overallTotal: Double
        let overallCount: Int
    }
    
    private let headerHeight: CGFloat = 40
    private let categoryRowHeight: CGFloat = 52
    private let assetRowHeight: CGFloat = 44
    private let leftColumnWidth: CGFloat = 130
    private let scrollCellWidth: CGFloat = 75
    
    // MARK: - Single-Pass Prepared Snapshot
    
    private struct PeriodSummary {
        let categories: [CategoryIncomeFlow]
        let totalIncome: Double
        let totalCount: Int
        let totalDividends: Double
        let totalInterest: Double
        let totalOther: Double
        let topAsset: (name: String, amount: Double)?
    }
    
    private struct PreparedDashboardSnapshot {
        let allPassiveTx: [AssetTransaction]
        let startingYear: Int
        let availableYears: [Int]
        let periodTx: [AssetTransaction]
        let periodBankEntries: [PassiveIncomeEntry]
        let periodSummary: PeriodSummary
        let yearlyRows: [YearlyIncomeRow]
        let lifetimeRows: [LifetimeIncomeRow]
        let trendChartData: [(label: String, amount: Double)]
        let amountByTxId: [PersistentIdentifier: Double]
    }
    
    private func prepareDashboardSnapshot() -> PreparedDashboardSnapshot {
        _ = (includeDividends, includeInterest, includeEpfIncome, includeBenefitsAndOther,
             includeBankSavingsInterest, includeBankPeriodicFdInterest, includeBankMaturityFdInterest)
        
        let calendar = Calendar.current
        let curYear = calendar.component(.year, from: Date())
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hasQuery = !query.isEmpty
        
        let customStart = calendar.startOfDay(for: customStartDate)
        let customEnd = calendar.date(bySettingHour: 23, minute: 59, second: 59, of: customEndDate) ?? customEndDate
        
        var categoryRateCache: [PersistentIdentifier: Double] = [:]
        var yearsSet: Set<Int> = [curYear]
        var minYear = curYear
        var hasAnyYear = false
        
        var allPassiveTx: [AssetTransaction] = []
        var filteredBaseTx: [AssetTransaction] = []
        var periodTx: [AssetTransaction] = []
        var amountByTxId: [PersistentIdentifier: Double] = [:]
        
        var totalIncome = 0.0
        var totalCount = 0
        var totalDividends = 0.0
        var totalInterest = 0.0
        var totalOther = 0.0
        var assetTotals: [String: Double] = [:]
        
        var yearlyTrendMap: [Int: Double] = [:]
        var lifetimeTrendMap: [Int: Double] = [:]
        
        for tx in transactions {
            guard isPassiveIncome(tx) else { continue }
            allPassiveTx.append(tx)
            
            let txYear = calendar.component(.year, from: tx.date)
            yearsSet.insert(txYear)
            if !hasAnyYear || txYear < minYear {
                minYear = txYear
                hasAnyYear = true
            }
            
            let group = incomeCategoryGroup(for: tx)
            if selectedIncomeFilter != .all && group != selectedIncomeFilter {
                continue
            }
            
            if hasQuery {
                let assetMatch = tx.asset?.name.lowercased().contains(query) ?? false
                let catMatch = tx.asset?.category?.name.lowercased().contains(query) ?? false
                let noteMatch = tx.notes?.lowercased().contains(query) ?? false
                let typeMatch = tx.rawType.lowercased().contains(query)
                if !assetMatch && !catMatch && !noteMatch && !typeMatch {
                    continue
                }
            }
            
            filteredBaseTx.append(tx)
            let amt = incomeAmount(for: tx, categoryRateCache: &categoryRateCache)
            amountByTxId[tx.persistentModelID] = amt
            
            if selectedPeriodType == .yearly {
                if txYear == selectedYear {
                    let txMonth = calendar.component(.month, from: tx.date)
                    yearlyTrendMap[txMonth, default: 0.0] += amt
                }
            } else if selectedPeriodType == .lifetime {
                lifetimeTrendMap[txYear, default: 0.0] += amt
            }
            
            let inPeriod: Bool = {
                switch selectedPeriodType {
                case .lifetime:
                    return true
                case .custom:
                    return tx.date >= customStart && tx.date <= customEnd
                case .yearly:
                    return txYear == selectedYear
                case .monthly:
                    let txMonth = calendar.component(.month, from: tx.date)
                    return txYear == selectedYear && txMonth == selectedMonth
                }
            }()
            
            if inPeriod {
                periodTx.append(tx)
                let assetName = tx.asset?.name ?? "Unknown Asset"
                assetTotals[assetName, default: 0.0] += amt
                totalIncome += amt
                totalCount += 1
                switch group {
                case .dividends: totalDividends += amt
                case .interest: totalInterest += amt
                case .benefits, .all: totalOther += amt
                }
            }
        }
        
        var periodBankEntries: [PassiveIncomeEntry] = []
        let allowBankEntries = (selectedIncomeFilter == .all || selectedIncomeFilter == .interest)
        
        for entry in bankIncomeEntries {
            guard entry.isValidBankPassiveIncome else { continue }
            let entryYear = calendar.component(.year, from: entry.creditDate)
            yearsSet.insert(entryYear)
            if !hasAnyYear || entryYear < minYear {
                minYear = entryYear
                hasAnyYear = true
            }
            
            guard allowBankEntries && PassiveIncomePreferences.isBankIncomeEntryAllowed(entry) else { continue }
            
            if hasQuery {
                let matchBank = entry.bankName.lowercased().contains(query)
                let matchAcc = entry.bankAccount?.nickname.lowercased().contains(query) ?? false
                let matchFD = entry.linkedFDNameSnapshot?.lowercased().contains(query) ?? false
                let matchType = entry.incomeType.rawValue.lowercased().contains(query)
                let matchNotes = entry.notes?.lowercased().contains(query) ?? false
                if !matchBank && !matchAcc && !matchFD && !matchType && !matchNotes {
                    continue
                }
            }
            
            let amt = entry.grossAmount.doubleValue
            if selectedPeriodType == .yearly {
                if entryYear == selectedYear {
                    let entryMonth = calendar.component(.month, from: entry.creditDate)
                    yearlyTrendMap[entryMonth, default: 0.0] += amt
                }
            } else if selectedPeriodType == .lifetime {
                lifetimeTrendMap[entryYear, default: 0.0] += amt
            }
            
            let inPeriod: Bool = {
                switch selectedPeriodType {
                case .lifetime:
                    return true
                case .custom:
                    return entry.creditDate >= customStart && entry.creditDate <= customEnd
                case .yearly:
                    return entryYear == selectedYear
                case .monthly:
                    let entryMonth = calendar.component(.month, from: entry.creditDate)
                    return entryYear == selectedYear && entryMonth == selectedMonth
                }
            }()
            
            if inPeriod {
                periodBankEntries.append(entry)
                let sourceName = entry.linkedFDNameSnapshot ?? entry.bankAccount?.displayTitle ?? entry.bankName
                assetTotals[sourceName, default: 0.0] += amt
                totalIncome += amt
                totalCount += 1
                totalInterest += amt
            }
        }
        
        let resolvedStartYear = hasAnyYear ? minYear : curYear
        let availableYears = yearsSet.sorted(by: >)
        
        // Build Monthly/Custom Category Breakdown only when displayed
        var categoryFlows: [CategoryIncomeFlow] = []
        if selectedPeriodType == .monthly || selectedPeriodType == .custom {
            let txByCategory = Dictionary(grouping: periodTx.compactMap { tx -> (PersistentIdentifier, AssetTransaction)? in
                guard let catId = tx.asset?.category?.persistentModelID else { return nil }
                return (catId, tx)
            }, by: { $0.0 })
            
            for category in categories {
                guard let pairs = txByCategory[category.persistentModelID], !pairs.isEmpty else { continue }
                let catTx = pairs.map { $0.1 }
                
                var catTotal = 0.0
                var catDiv = 0.0
                var catInt = 0.0
                var catOth = 0.0
                
                var assetAcc: [PersistentIdentifier: (name: String, total: Double, count: Int, div: Double, int: Double, oth: Double)] = [:]
                for tx in catTx {
                    let amt = amountByTxId[tx.persistentModelID] ?? 0.0
                    let group = incomeCategoryGroup(for: tx)
                    catTotal += amt
                    switch group {
                    case .dividends: catDiv += amt
                    case .interest: catInt += amt
                    case .benefits, .all: catOth += amt
                    }
                    
                    if let asset = tx.asset {
                        let aId = asset.persistentModelID
                        var entry = assetAcc[aId] ?? (asset.name, 0.0, 0, 0.0, 0.0, 0.0)
                        entry.total += amt
                        entry.count += 1
                        switch group {
                        case .dividends: entry.div += amt
                        case .interest: entry.int += amt
                        case .benefits, .all: entry.oth += amt
                        }
                        assetAcc[aId] = entry
                    }
                }
                
                let assetFlows = assetAcc.map { pair in
                    FlowItem(
                        id: "\(pair.key)",
                        name: pair.value.name,
                        totalIncome: pair.value.total,
                        count: pair.value.count,
                        dividendAmount: pair.value.div,
                        interestAmount: pair.value.int,
                        otherAmount: pair.value.oth
                    )
                }.sorted(by: { $0.totalIncome > $1.totalIncome })
                
                categoryFlows.append(CategoryIncomeFlow(
                    id: category.persistentModelID,
                    category: category,
                    totalIncome: catTotal,
                    count: catTx.count,
                    dividendAmount: catDiv,
                    interestAmount: catInt,
                    otherAmount: catOth,
                    assetFlows: assetFlows
                ))
            }
            categoryFlows.sort(by: { $0.totalIncome > $1.totalIncome })
        }
        
        // Build Yearly Matrix Rows only when selectedPeriodType == .yearly
        var yearlyRows: [YearlyIncomeRow] = []
        if selectedPeriodType == .yearly {
            let yearTxByCat = Dictionary(grouping: periodTx.compactMap { tx -> (PersistentIdentifier, AssetTransaction)? in
                guard let catId = tx.asset?.category?.persistentModelID else { return nil }
                return (catId, tx)
            }, by: { $0.0 })
            
            for category in categories {
                guard let pairs = yearTxByCat[category.persistentModelID], !pairs.isEmpty else { continue }
                var catMonthly: [Int: Double] = [:]
                var catMonthlyCounts: [Int: Int] = [:]
                var assetAcc: [PersistentIdentifier: (name: String, monthly: [Int: Double], counts: [Int: Int], total: Double, count: Int)] = [:]
                
                for (_, tx) in pairs {
                    let amt = amountByTxId[tx.persistentModelID] ?? 0.0
                    let month = calendar.component(.month, from: tx.date)
                    catMonthly[month, default: 0.0] += amt
                    catMonthlyCounts[month, default: 0] += 1
                    
                    if let asset = tx.asset {
                        let aId = asset.persistentModelID
                        var entry = assetAcc[aId] ?? (asset.name, [:], [:], 0.0, 0)
                        entry.monthly[month, default: 0.0] += amt
                        entry.counts[month, default: 0] += 1
                        entry.total += amt
                        entry.count += 1
                        assetAcc[aId] = entry
                    }
                }
                
                let assetRows = assetAcc
                    .filter { $0.value.total > 0 || $0.value.count > 0 }
                    .sorted { $0.value.name < $1.value.name }
                    .map { pair in
                        YearlyAssetIncomeRow(
                            id: "\(pair.key)",
                            name: pair.value.name,
                            monthlyIncome: pair.value.monthly,
                            monthlyCounts: pair.value.counts,
                            yearTotal: pair.value.total,
                            yearCount: pair.value.count
                        )
                    }
                
                let catTotal = catMonthly.values.reduce(0.0, +)
                let catCount = catMonthlyCounts.values.reduce(0, +)
                if catTotal > 0 || !assetRows.isEmpty {
                    yearlyRows.append(YearlyIncomeRow(
                        id: category.persistentModelID,
                        name: category.name,
                        currencyCode: category.currencyCode,
                        monthlyIncome: catMonthly,
                        monthlyCounts: catMonthlyCounts,
                        yearTotal: catTotal,
                        yearCount: catCount,
                        assetRows: assetRows
                    ))
                }
            }
        }
        
        // Build Lifetime Matrix Rows only when selectedPeriodType == .lifetime
        var lifetimeRows: [LifetimeIncomeRow] = []
        if selectedPeriodType == .lifetime {
            let lifeTxByCat = Dictionary(grouping: filteredBaseTx.compactMap { tx -> (PersistentIdentifier, AssetTransaction)? in
                guard let catId = tx.asset?.category?.persistentModelID else { return nil }
                return (catId, tx)
            }, by: { $0.0 })
            
            for category in categories {
                guard let pairs = lifeTxByCat[category.persistentModelID], !pairs.isEmpty else { continue }
                var catYearly: [Int: Double] = [:]
                var catYearlyCounts: [Int: Int] = [:]
                var assetAcc: [PersistentIdentifier: (name: String, yearly: [Int: Double], counts: [Int: Int], total: Double, count: Int)] = [:]
                
                for (_, tx) in pairs {
                    let amt = amountByTxId[tx.persistentModelID] ?? 0.0
                    let yr = calendar.component(.year, from: tx.date)
                    catYearly[yr, default: 0.0] += amt
                    catYearlyCounts[yr, default: 0] += 1
                    
                    if let asset = tx.asset {
                        let aId = asset.persistentModelID
                        var entry = assetAcc[aId] ?? (asset.name, [:], [:], 0.0, 0)
                        entry.yearly[yr, default: 0.0] += amt
                        entry.counts[yr, default: 0] += 1
                        entry.total += amt
                        entry.count += 1
                        assetAcc[aId] = entry
                    }
                }
                
                let assetRows = assetAcc
                    .filter { $0.value.total > 0 || $0.value.count > 0 }
                    .sorted { $0.value.name < $1.value.name }
                    .map { pair in
                        LifetimeAssetIncomeRow(
                            id: "\(pair.key)",
                            name: pair.value.name,
                            yearlyIncome: pair.value.yearly,
                            yearlyCounts: pair.value.counts,
                            overallTotal: pair.value.total,
                            overallCount: pair.value.count
                        )
                    }
                
                let catTotal = catYearly.values.reduce(0.0, +)
                let catCount = catYearlyCounts.values.reduce(0, +)
                if catTotal > 0 || !assetRows.isEmpty {
                    lifetimeRows.append(LifetimeIncomeRow(
                        id: category.persistentModelID,
                        name: category.name,
                        currencyCode: category.currencyCode,
                        yearlyIncome: catYearly,
                        yearlyCounts: catYearlyCounts,
                        overallTotal: catTotal,
                        overallCount: catCount,
                        assetRows: assetRows
                    ))
                }
            }
        }
        
        let trendChartData: [(label: String, amount: Double)] = {
            if selectedPeriodType == .yearly {
                return (1...12).map { month in
                    (label: monthAbbrev(month), amount: yearlyTrendMap[month] ?? 0.0)
                }
            } else if selectedPeriodType == .lifetime {
                return (resolvedStartYear...curYear).map { yr in
                    (label: String(yr), amount: lifetimeTrendMap[yr] ?? 0.0)
                }
            }
            return []
        }()
        
        let topAsst = assetTotals.max(by: { $0.value < $1.value }).map { (name: $0.key, amount: $0.value) }
        let summary = PeriodSummary(
            categories: categoryFlows,
            totalIncome: totalIncome,
            totalCount: totalCount,
            totalDividends: totalDividends,
            totalInterest: totalInterest,
            totalOther: totalOther,
            topAsset: topAsst
        )
        
        return PreparedDashboardSnapshot(
            allPassiveTx: allPassiveTx,
            startingYear: resolvedStartYear,
            availableYears: availableYears,
            periodTx: periodTx,
            periodBankEntries: periodBankEntries,
            periodSummary: summary,
            yearlyRows: yearlyRows,
            lifetimeRows: lifetimeRows,
            trendChartData: trendChartData,
            amountByTxId: amountByTxId
        )
    }
    
    // MARK: - Body View
    
    var body: some View {
        let snapshot = prepareDashboardSnapshot()
        let ignoredItems = ignoredRuleLabels
        let data = snapshot.periodSummary
        let currencyPrefix = displayInINR ? "₹" : ""
        ScrollView {
            LazyVStack(spacing: 16) {
                // Header Toolbar & Filters Card
                VStack(spacing: 14) {
                    // Row 1: Header Title
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("PASSIVE INCOME DASHBOARD")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(1.5)
                                .foregroundStyle(AppTheme.accent)
                            Text("Dividend & Income Insights")
                                .font(.title3.weight(.bold))
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    
                    // Row 2: Action Buttons (Income Rules & Log Income)
                    HStack(spacing: 10) {
                        Button {
                            showCategoryRulesSheet = true
                        } label: {
                            let ignoredCount = ignoredItems.count
                            HStack(spacing: 6) {
                                Image(systemName: "slider.horizontal.3")
                                Text(ignoredCount > 0 ? "Income Rules (\(ignoredCount) Ignored)" : "Income Rules")
                            }
                            .font(.system(size: 12, weight: .bold))
                            .lineLimit(1)
                            .foregroundStyle(ignoredCount > 0 ? AppTheme.warning : AppTheme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background((ignoredCount > 0 ? AppTheme.warning : AppTheme.accent).opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        
                        Button {
                            showLogIncomeSheet = true
                        } label: {
                            Label("Log Income", systemImage: "plus.circle.fill")
                                .font(.system(size: 12, weight: .bold))
                                .lineLimit(1)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(AppTheme.profitGradient)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .shadow(color: AppTheme.profit.opacity(0.3), radius: 4, x: 0, y: 2)
                        }
                        .buttonStyle(.plain)
                    }
                    
                    Divider()
                    
                    // Period Type Selector
                    Picker("Period Type", selection: $selectedPeriodType) {
                        ForEach(PeriodType.allCases) { type in
                            Text(type.rawValue).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                    
                    // Period Controls & Filters Row
                    if selectedPeriodType == .custom {
                        HStack(spacing: 12) {
                            HStack(spacing: 6) {
                                Text("From:")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.secondary)
                                DatePicker("", selection: $customStartDate, displayedComponents: .date)
                                    .labelsHidden()
                            }
                            
                            HStack(spacing: 6) {
                                Text("To:")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.secondary)
                                DatePicker("", selection: $customEndDate, displayedComponents: .date)
                                    .labelsHidden()
                            }
                            
                            Spacer()
                            
                            // Income Category Filter Menu
                            Picker("Filter Type", selection: $selectedIncomeFilter) {
                                ForEach(IncomeTypeFilter.allCases) { filter in
                                    Text(filter.rawValue).tag(filter)
                                }
                            }
                            .pickerStyle(.menu)
                            .font(.system(size: 12, weight: .medium))
                        }
                    } else {
                        HStack(spacing: 12) {
                            if selectedPeriodType != .lifetime {
                                // Year Menu
                                Menu {
                                    Picker("Year", selection: $selectedYear) {
                                        ForEach(snapshot.availableYears, id: \.self) { year in
                                            Text(String(year)).tag(year)
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text("Year: \(String(selectedYear))")
                                            .font(.system(size: 12, weight: .bold))
                                        Image(systemName: "chevron.down")
                                            .font(.caption2)
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(AppTheme.accent)
                                    .clipShape(Capsule())
                                }
                                
                                // Month Menu
                                if selectedPeriodType == .monthly {
                                    Menu {
                                        Picker("Month", selection: $selectedMonth) {
                                            ForEach(months, id: \.self) { month in
                                                Text(monthName(for: month)).tag(month)
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Text(monthName(for: selectedMonth))
                                                .font(.system(size: 12, weight: .bold))
                                            Image(systemName: "chevron.down")
                                                .font(.caption2)
                                        }
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(AppTheme.accentSecondary)
                                        .clipShape(Capsule())
                                    }
                                }
                            }
                            
                            Spacer()
                            
                            // Income Category Filter Menu
                            Picker("Filter Type", selection: $selectedIncomeFilter) {
                                ForEach(IncomeTypeFilter.allCases) { filter in
                                    Text(filter.rawValue).tag(filter)
                                }
                            }
                            .pickerStyle(.menu)
                            .font(.system(size: 12, weight: .medium))
                        }
                    }
                    
                    // Search Bar
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Search asset, category, or note...", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(.tertiarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    
                    if !ignoredItems.isEmpty {
                        Button {
                            showCategoryRulesSheet = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "line.3.horizontal.decrease.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.warning)
                                Text("Ignoring: \(ignoredItems.joined(separator: ", "))")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer()
                                Text("Edit")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(AppTheme.accent)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(AppTheme.warning.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .modifier(AppTheme.cardStyle())
                .padding(.horizontal, 20)
                
                // MARK: - Key Passive Income Insight Cards
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        // Total Passive Income Card
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("TOTAL PASSIVE INCOME")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Image(systemName: "banknote.fill")
                                    .foregroundStyle(AppTheme.profit)
                            }
                            
                            Text("\(currencyPrefix)\(data.totalIncome.formattedComma)")
                                .font(.system(size: 22, weight: .black, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AppTheme.profit)
                            
                            Text(selectedPeriodType == .monthly
                                 ? "\(monthName(for: selectedMonth)) \(selectedYear)"
                                 : (selectedPeriodType == .yearly
                                    ? "Calendar Year \(selectedYear)"
                                    : (selectedPeriodType == .lifetime
                                       ? "Lifetime (\(snapshot.startingYear) - \(currentYear))"
                                       : "\(customStartDate.formatted(date: .abbreviated, time: .omitted)) - \(customEndDate.formatted(date: .abbreviated, time: .omitted))")))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .modifier(AppTheme.cardStyle())
                        
                        // Income Payout Count & Monthly Rate Card
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("PAYOUTS & RATE")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Image(systemName: "arrow.up.right.circle.fill")
                                    .foregroundStyle(AppTheme.accent)
                            }
                            
                            Text("\(data.totalCount) Receipts")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .foregroundStyle(.primary)
                            
                            let monthlyAvg: Double = {
                                switch selectedPeriodType {
                                case .monthly:
                                    return data.totalIncome
                                case .yearly:
                                    return data.totalIncome / 12.0
                                case .lifetime:
                                    return data.totalIncome / max(1.0, Double(currentYear - snapshot.startingYear + 1) * 12.0)
                                case .custom:
                                    let days = max(1, Calendar.current.dateComponents([.day], from: customStartDate, to: customEndDate).day ?? 1)
                                    let months = max(1.0, Double(days) / 30.4375)
                                    return data.totalIncome / months
                                }
                            }()
                            Text("Avg: \(currencyPrefix)\(monthlyAvg.formattedComma)/mo")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(AppTheme.accent)
                        }
                        .frame(maxWidth: .infinity)
                        .modifier(AppTheme.cardStyle())
                    }
                    
                    // Top Yielding Asset & Breakdown Banner
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("TOP PRODUCING ASSET")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.secondary)
                            if let top = data.topAsset {
                                Text(top.name)
                                    .font(.system(size: 14, weight: .bold))
                                    .lineLimit(1)
                                Text("\(currencyPrefix)\(top.amount.formattedComma) Payout")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(AppTheme.profit)
                            } else {
                                Text("No payouts logged")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        
                        Divider()
                        
                        // Breakdown Pill
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("BREAKDOWN BY TYPE")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text("Dividends: \(currencyPrefix)\(data.totalDividends.formattedCompact)")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(AppTheme.profit)
                                    Text("Interest: \(currencyPrefix)\(data.totalInterest.formattedCompact)")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(AppTheme.accent)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .modifier(AppTheme.cardStyle())
                }
                .padding(.horizontal, 20)
                
                // MARK: - Consolidated Passive Income Analytics (Banking + Investments)
                if !bankIncomeEntries.isEmpty || !snapshot.allPassiveTx.isEmpty {
                    ConsolidatedPassiveIncomeSection(
                        bankEntries: bankIncomeEntries,
                        assetTransactions: snapshot.allPassiveTx,
                        currencies: currencies
                    )
                    .padding(.horizontal, 20)
                }
                
                // MARK: - Visual Bar Chart Insights
                if selectedPeriodType == .yearly || selectedPeriodType == .lifetime {
                    incomeTrendChartView(chartData: snapshot.trendChartData)
                        .padding(.horizontal, 20)
                }
                
                // MARK: - Matrix Grid & Categorized Breakdown
                if selectedPeriodType == .yearly {
                    let yearlyRows = snapshot.yearlyRows
                    if yearlyRows.isEmpty {
                        ContentUnavailableView(
                            "No Passive Income in \(String(selectedYear))",
                            systemImage: "banknote",
                            description: Text("No dividends or interest transactions recorded for \(String(selectedYear)).")
                        )
                        .padding(.vertical, 30)
                    } else {
                        yearlyIncomeGridView(rows: yearlyRows)
                    }
                } else if selectedPeriodType == .lifetime {
                    let lifetimeRows = snapshot.lifetimeRows
                    if lifetimeRows.isEmpty {
                        ContentUnavailableView(
                            "No Lifetime Passive Income",
                            systemImage: "banknote",
                            description: Text("No dividends or interest transactions recorded across your portfolio.")
                        )
                        .padding(.vertical, 30)
                    } else {
                        lifetimeIncomeGridView(rows: lifetimeRows, startYear: snapshot.startingYear)
                    }
                } else {
                    // Monthly / Custom Breakdown
                    if data.categories.isEmpty && snapshot.periodBankEntries.isEmpty {
                        ContentUnavailableView(
                            selectedPeriodType == .custom ? "No Income in Selected Range" : "No Income in \(monthName(for: selectedMonth))",
                            systemImage: "banknote",
                            description: Text(selectedPeriodType == .custom
                                ? "No dividend or interest payments were logged between \(customStartDate.formatted(date: .abbreviated, time: .omitted)) and \(customEndDate.formatted(date: .abbreviated, time: .omitted))."
                                : "No dividend or interest payments were logged for \(monthName(for: selectedMonth)) \(selectedYear).")
                        )
                        .padding(.vertical, 30)
                    } else {
                        if !snapshot.periodBankEntries.isEmpty {
                            bankInterestSummaryCard(entries: snapshot.periodBankEntries)
                                .padding(.horizontal, 20)
                        }
                        if !data.categories.isEmpty {
                            monthlyIncomeListView(categories: data.categories)
                        }
                    }
                }
                
                // MARK: - Transaction Log Section
                incomeTransactionHistorySection(
                    periodTx: snapshot.periodTx,
                    periodBank: snapshot.periodBankEntries,
                    amountByTxId: snapshot.amountByTxId
                )
                    .padding(.horizontal, 20)
                
                Spacer(minLength: 40)
            }
            .padding(.vertical)
        }
        .navigationTitle("Passive Income")
        .sheet(isPresented: $showLogIncomeSheet) {
            LogIncomeFormSheet()
        }
        .sheet(isPresented: $showCategoryRulesSheet) {
            CategoryPassiveIncomeRulesSheet()
        }
    }
    
    // MARK: - Bar Chart Trend View
    @ViewBuilder
    private func incomeTrendChartView(chartData: [(label: String, amount: Double)]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(selectedPeriodType == .yearly ? "Monthly Passive Income Trend (\(selectedYear))" : "Lifetime Income Growth Trend")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
            }
            
            let maxVal = max(1.0, chartData.map { $0.amount }.max() ?? 1.0)
            
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(chartData.indices, id: \.self) { idx in
                    let item = chartData[idx]
                    let heightRatio = min(1.0, max(0.05, item.amount / maxVal))
                    
                    VStack(spacing: 4) {
                        if item.amount > 0 {
                            Text(displayInINR ? "₹\(item.amount.formattedCompact)" : item.amount.formattedCompact)
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(AppTheme.profit)
                                .lineLimit(1)
                        }
                        
                        GeometryReader { geo in
                            VStack {
                                Spacer()
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(item.amount > 0 ? AppTheme.profitGradient : LinearGradient(colors: [Color.gray.opacity(0.2)], startPoint: .top, endPoint: .bottom))
                                    .frame(height: max(4, geo.size.height * CGFloat(heightRatio)))
                            }
                        }
                        .frame(height: 90)
                        
                        Text(item.label)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(height: 125)
        }
        .modifier(AppTheme.cardStyle())
    }
    
    @ViewBuilder
    private func bankInterestSummaryCard(entries: [PassiveIncomeEntry]) -> some View {
        let total = entries.reduce(0.0) { $0 + $1.grossAmount.doubleValue }
        let tds = entries.reduce(0.0) { $0 + $1.tdsAmount.doubleValue }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bank Interest Income")
                        .font(.headline)
                    Text("\(entries.count) Savings & FD Interest Credit\(entries.count == 1 ? "" : "s")")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("₹\(total.formattedComma)")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.profit)
                    if tds > 0 {
                        Text("TDS: ₹\(tds.formattedComma)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Divider()
            ForEach(entries.prefix(10)) { entry in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.linkedFDNameSnapshot ?? entry.bankAccount?.displayTitle ?? entry.bankName)
                            .font(.caption.weight(.semibold))
                        Text("\(entry.incomeType.rawValue) · \(entry.creditDate.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("₹\(entry.grossAmount.doubleValue.formattedComma)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.profit)
                }
            }
        }
        .modifier(AppTheme.cardStyle())
    }
    
    // MARK: - Monthly List Components
    @ViewBuilder
    private func monthlyCategoryCard(_ catFlow: CategoryIncomeFlow) -> some View {
        VStack(spacing: 0) {
            Button {
                toggleCategory(catFlow.id)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(catFlow.category.name)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text("(\(displayInINR ? "INR ₹" : catFlow.category.currencyCode))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text("\(catFlow.count) Income Payouts")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(displayInINR ? "₹" : "")\(catFlow.totalIncome.formattedComma)")
                            .font(.subheadline)
                            .fontWeight(.bold)
                            .foregroundStyle(AppTheme.profit)
                    }
                    
                    Image(systemName: expandedCategories.contains(catFlow.id) ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 8)
                }
                .padding(14)
                .background(Color(.systemGray6))
            }
            .buttonStyle(.plain)
            
            if expandedCategories.contains(catFlow.id) {
                VStack(spacing: 0) {
                    Divider()
                    ForEach(catFlow.assetFlows) { assetFlow in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(assetFlow.name)
                                    .font(.footnote).fontWeight(.semibold)
                                    .foregroundStyle(.primary)
                                Text("\(assetFlow.count) Payouts")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            
                            Text("\(displayInINR ? "₹" : "")\(assetFlow.totalIncome.formattedComma)")
                                .font(.caption).fontWeight(.bold)
                                .foregroundStyle(AppTheme.profit)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        Divider()
                    }
                }
                .background(Color(.systemGray6).opacity(0.3))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color(.systemGray5), lineWidth: 1)
        )
        .padding(.horizontal, 20)
    }
    
    @ViewBuilder
    private func monthlyIncomeListView(categories: [CategoryIncomeFlow]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Category & Asset Breakdown")
                .font(.headline)
                .padding(.horizontal, 20)
            
            ForEach(categories) { catFlow in
                monthlyCategoryCard(catFlow)
            }
        }
    }
    
    // MARK: - Yearly Grid Components
    @ViewBuilder
    private func yearlyLeftColumn(rows: [YearlyIncomeRow]) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Category / Asset")
                    .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(width: leftColumnWidth, height: headerHeight)
            .background(Color(.systemGray5))
            
            Divider()
            
            ForEach(rows) { row in
                HStack {
                    Text(row.name)
                        .font(.caption).fontWeight(.bold).foregroundStyle(AppTheme.accent)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 8)
                .frame(width: leftColumnWidth, height: categoryRowHeight)
                .background(Color(.systemGray6))
                
                ForEach(row.assetRows) { assetRow in
                    HStack {
                        Text("  \(assetRow.name)")
                            .font(.caption2).foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .frame(width: leftColumnWidth, height: assetRowHeight)
                    .background(Color(.systemBackground))
                }
            }
            
            HStack {
                Text("TOTAL INCOME")
                    .font(.caption2).fontWeight(.black).foregroundStyle(.primary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(width: leftColumnWidth, height: categoryRowHeight)
            .background(AppTheme.profit.opacity(0.15))
        }
    }

    @ViewBuilder
    private func yearlyMiddleGrid(rows: [YearlyIncomeRow]) -> some View {
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(months, id: \.self) { month in
                        Text(monthAbbrev(month))
                            .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                            .frame(width: scrollCellWidth, height: headerHeight)
                            .background(Color(.systemGray5))
                    }
                    Text("TOTAL")
                        .font(.caption2).fontWeight(.bold).foregroundStyle(AppTheme.profit)
                        .frame(width: scrollCellWidth + 15, height: headerHeight)
                        .background(Color(.systemGray4))
                }
                
                Divider()
                
                ForEach(rows) { row in
                    HStack(spacing: 0) {
                        ForEach(months, id: \.self) { month in
                            let val = row.monthlyIncome[month] ?? 0.0
                            Text(val > 0 ? val.formattedCompact : "-")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(val > 0 ? AppTheme.profit : .secondary.opacity(0.4))
                                .frame(width: scrollCellWidth, height: categoryRowHeight)
                                .background(val > 0 ? AppTheme.profit.opacity(0.1) : Color(.systemGray6))
                        }
                        
                        Text(row.yearTotal.formattedCompact)
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .foregroundStyle(AppTheme.profit)
                            .frame(width: scrollCellWidth + 15, height: categoryRowHeight)
                            .background(AppTheme.profit.opacity(0.18))
                    }
                    
                    ForEach(row.assetRows) { assetRow in
                        HStack(spacing: 0) {
                            ForEach(months, id: \.self) { month in
                                let val = assetRow.monthlyIncome[month] ?? 0.0
                                Text(val > 0 ? val.formattedCompact : "-")
                                    .font(.system(size: 9, weight: val > 0 ? .semibold : .regular))
                                    .foregroundStyle(val > 0 ? Color.primary : Color.secondary.opacity(0.4))
                                    .frame(width: scrollCellWidth, height: assetRowHeight)
                                    .background(val > 0 ? AppTheme.profit.opacity(0.06) : Color(.systemBackground))
                            }
                            
                            Text(assetRow.yearTotal.formattedCompact)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(AppTheme.profit)
                                .frame(width: scrollCellWidth + 15, height: assetRowHeight)
                                .background(AppTheme.profit.opacity(0.1))
                        }
                    }
                }
                
                HStack(spacing: 0) {
                    ForEach(months, id: \.self) { month in
                        let mSum = rows.reduce(0.0) { $0 + ($1.monthlyIncome[month] ?? 0.0) }
                        Text(mSum > 0 ? mSum.formattedCompact : "-")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.profit)
                            .frame(width: scrollCellWidth, height: categoryRowHeight)
                            .background(AppTheme.profit.opacity(0.15))
                    }
                    
                    let yearTotalSum = rows.reduce(0.0) { $0 + $1.yearTotal }
                    Text(yearTotalSum.formattedCompact)
                        .font(.system(size: 12, weight: .black, design: .rounded))
                        .foregroundStyle(AppTheme.profit)
                        .frame(width: scrollCellWidth + 15, height: categoryRowHeight)
                        .background(AppTheme.profit.opacity(0.25))
                }
            }
        }
    }

    @ViewBuilder
    private func yearlyIncomeGridView(rows: [YearlyIncomeRow]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Yearly Income Grid (\(selectedYear))")
                .font(.headline)
                .padding(.horizontal, 20)
            
            HStack(spacing: 0) {
                yearlyLeftColumn(rows: rows)
                Divider()
                yearlyMiddleGrid(rows: rows)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.systemGray4), lineWidth: 1))
            .padding(.horizontal, 20)
        }
    }
    
    // MARK: - Lifetime Grid Components
    @ViewBuilder
    private func lifetimeLeftColumn(rows: [LifetimeIncomeRow]) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Category / Asset")
                    .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(width: leftColumnWidth, height: headerHeight, alignment: .leading)
            .background(Color(.systemGray5))
            
            Divider()
            
            ForEach(rows) { row in
                HStack {
                    Text(row.name)
                        .font(.caption).fontWeight(.bold).foregroundStyle(AppTheme.accent)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 8)
                .frame(width: leftColumnWidth, height: categoryRowHeight)
                .background(Color(.systemGray6))
                
                ForEach(row.assetRows) { assetRow in
                    HStack {
                        Text("  \(assetRow.name)")
                            .font(.caption2).foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .frame(width: leftColumnWidth, height: assetRowHeight)
                    .background(Color(.systemBackground))
                }
            }
            
            HStack {
                Text("TOTAL LIFETIME")
                    .font(.caption2).fontWeight(.black).foregroundStyle(.primary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(width: leftColumnWidth, height: categoryRowHeight)
            .background(AppTheme.profit.opacity(0.15))
        }
    }

    @ViewBuilder
    private func lifetimeMiddleGrid(rows: [LifetimeIncomeRow], yearsRange: [Int]) -> some View {
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(yearsRange, id: \.self) { yr in
                        Text(String(yr))
                            .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                            .frame(width: scrollCellWidth, height: headerHeight)
                            .background(Color(.systemGray5))
                    }
                    Text("OVERALL")
                        .font(.caption2).fontWeight(.bold).foregroundStyle(AppTheme.profit)
                        .frame(width: scrollCellWidth + 15, height: headerHeight)
                        .background(Color(.systemGray4))
                }
                
                Divider()
                
                ForEach(rows) { row in
                    HStack(spacing: 0) {
                        ForEach(yearsRange, id: \.self) { yr in
                            let val = row.yearlyIncome[yr] ?? 0.0
                            Text(val > 0 ? val.formattedCompact : "-")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(val > 0 ? AppTheme.profit : Color.secondary.opacity(0.4))
                                .frame(width: scrollCellWidth, height: categoryRowHeight)
                                .background(val > 0 ? AppTheme.profit.opacity(0.1) : Color(.systemGray6))
                        }
                        
                        Text(row.overallTotal.formattedCompact)
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .foregroundStyle(AppTheme.profit)
                            .frame(width: scrollCellWidth + 15, height: categoryRowHeight)
                            .background(AppTheme.profit.opacity(0.18))
                    }
                    
                    ForEach(row.assetRows) { assetRow in
                        HStack(spacing: 0) {
                            ForEach(yearsRange, id: \.self) { yr in
                                let val = assetRow.yearlyIncome[yr] ?? 0.0
                                Text(val > 0 ? val.formattedCompact : "-")
                                    .font(.system(size: 9, weight: val > 0 ? .semibold : .regular))
                                    .foregroundStyle(val > 0 ? Color.primary : Color.secondary.opacity(0.4))
                                    .frame(width: scrollCellWidth, height: assetRowHeight)
                                    .background(val > 0 ? AppTheme.profit.opacity(0.06) : Color(.systemBackground))
                            }
                            
                            Text(assetRow.overallTotal.formattedCompact)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(AppTheme.profit)
                                .frame(width: scrollCellWidth + 15, height: assetRowHeight)
                                .background(AppTheme.profit.opacity(0.1))
                        }
                    }
                }
                
                HStack(spacing: 0) {
                    ForEach(yearsRange, id: \.self) { yr in
                        let ySum = rows.reduce(0.0) { $0 + ($1.yearlyIncome[yr] ?? 0.0) }
                        Text(ySum > 0 ? ySum.formattedCompact : "-")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.profit)
                            .frame(width: scrollCellWidth, height: categoryRowHeight)
                            .background(AppTheme.profit.opacity(0.15))
                    }
                    
                    let overallSum = rows.reduce(0.0) { $0 + $1.overallTotal }
                    Text(overallSum.formattedCompact)
                        .font(.system(size: 12, weight: .black, design: .rounded))
                        .foregroundStyle(AppTheme.profit)
                        .frame(width: scrollCellWidth + 15, height: categoryRowHeight)
                        .background(AppTheme.profit.opacity(0.25))
                }
            }
        }
    }

    @ViewBuilder
    private func lifetimeIncomeGridView(rows: [LifetimeIncomeRow], startYear: Int) -> some View {
        let yearsRange = Array(startYear...currentYear)
        
        VStack(alignment: .leading, spacing: 8) {
            Text("Lifetime Income Grid (\(startYear) - \(currentYear))")
                .font(.headline)
                .padding(.horizontal, 20)
            
            HStack(spacing: 0) {
                lifetimeLeftColumn(rows: rows)
                Divider()
                lifetimeMiddleGrid(rows: rows, yearsRange: yearsRange)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.systemGray4), lineWidth: 1))
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Transaction History List
    @ViewBuilder
    private func incomeTransactionHistorySection(
        periodTx: [AssetTransaction],
        periodBank: [PassiveIncomeEntry],
        amountByTxId: [PersistentIdentifier: Double]
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            let sectionTitle: String = {
                switch selectedPeriodType {
                case .monthly: return "Income Receipts (\(monthName(for: selectedMonth)) \(selectedYear))"
                case .yearly: return "Income Receipts (\(selectedYear))"
                case .lifetime: return "Income Receipts (Lifetime)"
                case .custom: return "Income Receipts (\(customStartDate.formatted(date: .abbreviated, time: .omitted)) - \(customEndDate.formatted(date: .abbreviated, time: .omitted)))"
                }
            }()
            
            HStack {
                Text(sectionTitle)
                    .font(.headline)
                Spacer()
                Text("\(periodTx.count + periodBank.count) items")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            
            let sortedTx = periodTx.sorted(by: { $0.date > $1.date })
            let recentTx = Array(sortedTx.prefix(50))
            let recentBank = Array(periodBank.sorted(by: { $0.creditDate > $1.creditDate }).prefix(50))
            
            if recentTx.isEmpty && recentBank.isEmpty {
                Text("No income transaction receipts logged for this period.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                VStack(spacing: 8) {
                    ForEach(recentBank) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(entry.linkedFDNameSnapshot ?? entry.bankAccount?.displayTitle ?? entry.bankName)
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(.primary)
                                    
                                    Text(entry.incomeType.rawValue)
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(AppTheme.accent.opacity(0.15))
                                        .foregroundStyle(AppTheme.accent)
                                        .clipShape(Capsule())
                                }
                                
                                HStack(spacing: 8) {
                                    Text(entry.creditDate.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text("• \(entry.financialYear)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if entry.tdsAmount > 0 {
                                        Text("• TDS ₹\(entry.tdsAmount.doubleValue.formattedComma)")
                                            .font(.caption2)
                                            .foregroundStyle(AppTheme.warning)
                                    }
                                }
                            }
                            
                            Spacer()
                            
                            Text("\(displayInINR ? "₹" : "")\(entry.grossAmount.doubleValue.formattedComma)")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AppTheme.profit)
                        }
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppTheme.subtleBorder, lineWidth: 1))
                    }
                    ForEach(recentTx, id: \.persistentModelID) { tx in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(tx.asset?.name ?? "Unknown Asset")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(.primary)
                                    
                                    Text(tx.rawType)
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(AppTheme.profit.opacity(0.15))
                                        .foregroundStyle(AppTheme.profit)
                                        .clipShape(Capsule())
                                }
                                
                                HStack(spacing: 8) {
                                    Text(tx.date.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if let broker = tx.broker {
                                        Text("• \(broker.name)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let notes = tx.notes, !notes.isEmpty {
                                        Text("• \(notes)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            
                            Spacer()
                            
                            VStack(alignment: .trailing, spacing: 2) {
                                let amt = amountByTxId[tx.persistentModelID] ?? 0.0
                                Text("\(displayInINR ? "₹" : "")\(amt.formattedComma)")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(AppTheme.profit)
                                
                                if displayInINR, let cat = tx.asset?.category, cat.currencyCode != "INR" {
                                    Text("\(cat.currencyCode) \(tx.amount.formattedComma)")
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppTheme.subtleBorder, lineWidth: 1))
                    }
                }
            }
        }
    }
    
    private func toggleCategory(_ id: PersistentIdentifier) {
        withAnimation(.easeInOut(duration: 0.25)) {
            if expandedCategories.contains(id) {
                expandedCategories.remove(id)
            } else {
                expandedCategories.insert(id)
            }
        }
    }
}

// MARK: - Log Income Form Sheet
struct LogIncomeFormSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    @Query(sort: \Asset.name) private var assets: [Asset]
    @Query(sort: \Broker.name) private var brokers: [Broker]
    
    @State private var selectedAsset: Asset?
    @State private var incomeType: String = "DIVIDEND"
    @State private var amountInput: String = ""
    @State private var selectedDate: Date = Date()
    @State private var selectedBroker: Broker?
    @State private var notesInput: String = ""
    
    let incomeTypes = ["DIVIDEND", "INTEREST", "COUPON", "BONUS", "SURVIVAL_BENEFIT"]
    
    var body: some View {
        NavigationStack {
            Form {
                Section("ASSET & TYPE") {
                    Picker("Select Asset", selection: $selectedAsset) {
                        Text("Choose an asset...").tag(nil as Asset?)
                        ForEach(assets) { asset in
                            Text("\(asset.name) (\(asset.category?.name ?? "General"))")
                                .tag(asset as Asset?)
                        }
                    }
                    
                    Picker("Income Type", selection: $incomeType) {
                        ForEach(incomeTypes, id: \.self) { type in
                            Text(type.capitalized.replacingOccurrences(of: "_", with: " ")).tag(type)
                        }
                    }
                }
                
                Section("AMOUNT & DATE") {
                    HStack {
                        Text("Payout Amount")
                        Spacer()
                        TextField("0.00", text: $amountInput)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                    }
                    
                    DatePicker("Date Received", selection: $selectedDate, displayedComponents: .date)
                    
                    if !brokers.isEmpty {
                        Picker("Broker / Account", selection: $selectedBroker) {
                            Text("None").tag(nil as Broker?)
                            ForEach(brokers) { broker in
                                Text(broker.name).tag(broker as Broker?)
                            }
                        }
                    }
                }
                
                Section("NOTES & MEMO") {
                    TextField("e.g. Q3 Dividend Payout or FD Interest", text: $notesInput)
                }
            }
            .navigationTitle("Log Passive Income")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save Income") {
                        saveIncome()
                    }
                    .disabled(selectedAsset == nil || Double(amountInput) == nil || (Double(amountInput) ?? 0) <= 0)
                    .bold()
                }
            }
            .onAppear {
                if selectedAsset == nil {
                    selectedAsset = assets.first
                }
            }
        }
    }
    
    private func saveIncome() {
        guard let asset = selectedAsset, let amount = Double(amountInput), amount > 0 else { return }
        
        let tx = AssetTransaction(
            type: .dividend,
            rawType: incomeType,
            units: 0,
            pricePerUnit: amount,
            date: selectedDate,
            notes: notesInput.isEmpty ? nil : notesInput,
            createdAt: Date(),
            asset: asset,
            broker: selectedBroker
        )
        
        modelContext.insert(tx)
        try? modelContext.save()
        dismiss()
    }
}

// MARK: - Category Passive Income Rules Sheet
struct CategoryPassiveIncomeRulesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Category.name) private var categories: [Category]
    
    @AppStorage(PassiveIncomePreferences.Keys.includeDividends) private var includeDividends: Bool = true
    @AppStorage(PassiveIncomePreferences.Keys.includeInterest) private var includeInterest: Bool = true
    @AppStorage(PassiveIncomePreferences.Keys.includeEpfIncome) private var includeEpfIncome: Bool = true
    @AppStorage(PassiveIncomePreferences.Keys.includeBenefitsAndOther) private var includeBenefitsAndOther: Bool = true
    @AppStorage(PassiveIncomePreferences.Keys.includeBankSavingsInterest) private var includeBankSavingsInterest: Bool = true
    @AppStorage(PassiveIncomePreferences.Keys.includeBankPeriodicFdInterest) private var includeBankPeriodicFdInterest: Bool = true
    @AppStorage(PassiveIncomePreferences.Keys.includeBankMaturityFdInterest) private var includeBankMaturityFdInterest: Bool = true
    
    @State private var cachedTypesByCategory: [PersistentIdentifier: [(id: String, name: String, icon: String)]] = [:]
    
    private var configurableCategories: [Category] {
        categories.filter { !$0.isBankCategory || !$0.assets.isEmpty }
    }
    
    private func types(for category: Category) -> [(id: String, name: String, icon: String)] {
        if let cached = cachedTypesByCategory[category.persistentModelID] {
            return cached
        }
        return category.allowedPassiveTransactionTypes(includeExistingTransactions: false)
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $includeDividends) {
                        Label("Dividends (Stocks & Mutual Funds)", systemImage: "banknote.fill")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .tint(AppTheme.accent)
                    
                    Toggle(isOn: $includeInterest) {
                        Label("Investment Interest (Bonds, FDs, Post Office)", systemImage: "percent")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .tint(AppTheme.accent)
                    
                    Toggle(isOn: $includeEpfIncome) {
                        Label("EPF Interest & Payouts", systemImage: "building.columns.fill")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .tint(AppTheme.accent)
                    
                    Toggle(isOn: $includeBenefitsAndOther) {
                        Label("Coupons, Policy Bonuses & Benefits", systemImage: "giftcard.fill")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .tint(AppTheme.accent)
                } header: {
                    Text("Income Types (All Periods)")
                } footer: {
                    Text("Unselect any income type to exclude it from Monthly, Yearly, Lifetime, and Consolidated Passive Income views.")
                }
                
                Section {
                    Toggle(isOn: $includeBankSavingsInterest) {
                        Label("Bank Savings Interest", systemImage: "indianrupeesign.circle.fill")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .tint(AppTheme.accent)
                    
                    Toggle(isOn: $includeBankPeriodicFdInterest) {
                        Label("Periodic FD Interest (Monthly / Quarterly)", systemImage: "calendar.badge.clock")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .tint(AppTheme.accent)
                    
                    Toggle(isOn: $includeBankMaturityFdInterest) {
                        Label("Maturity / Cumulative FD Interest", systemImage: "flag.checkered.circle.fill")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .tint(AppTheme.accent)
                } header: {
                    Text("Banking Module Interest")
                } footer: {
                    Text("Turn off Maturity / Cumulative FD Interest if you only want recurring passive payouts counted.")
                }
                
                Section {
                    Button {
                        includeDividends = true
                        includeInterest = true
                        includeEpfIncome = true
                        includeBenefitsAndOther = true
                        includeBankSavingsInterest = true
                        includeBankPeriodicFdInterest = true
                        includeBankMaturityFdInterest = true
                        for cat in configurableCategories {
                            let allIds = Set(types(for: cat).map { $0.id })
                            cat.passiveTransactionTypes = allIds
                        }
                        try? modelContext.save()
                    } label: {
                        HStack {
                            Image(systemName: "arrow.counterclockwise.circle.fill")
                            Text("Include All Types & Categories")
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                    }
                } header: {
                    Text("Category-Wise Rules")
                } footer: {
                    Text("Select or ignore specific transaction types per Asset Category (for example, ignore Post Office or EPF interest when it is not paid out monthly). All changes are saved automatically.")
                }
                
                ForEach(configurableCategories) { cat in
                    let availableTypes = types(for: cat)
                    let activeTypes = cat.passiveTransactionTypes
                    let allSelected = activeTypes.count >= availableTypes.count && !availableTypes.isEmpty
                    let noneSelected = activeTypes.isEmpty
                    
                    Section {
                        ForEach(availableTypes, id: \.id) { item in
                            let isChecked = activeTypes.contains(item.id)
                            Toggle(isOn: Binding(
                                get: { isChecked },
                                set: { newValue in
                                    var current = cat.passiveTransactionTypes
                                    if newValue {
                                        current.insert(item.id)
                                    } else {
                                        current.remove(item.id)
                                    }
                                    cat.passiveTransactionTypes = current
                                }
                            )) {
                                HStack(spacing: 8) {
                                    Image(systemName: item.icon)
                                        .font(.caption)
                                        .foregroundStyle(isChecked ? AppTheme.accent : .secondary)
                                    Text(item.name)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(isChecked ? .primary : .secondary)
                                }
                            }
                            .tint(AppTheme.accent)
                        }
                    } header: {
                        HStack(spacing: 8) {
                            Text("\(cat.name) (\(cat.currencyCode))")
                                .font(.caption.weight(.bold))
                            
                            Text(noneSelected ? "IGNORED" : (allSelected ? "INCLUDED" : "PARTIAL"))
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background((noneSelected ? AppTheme.loss : (allSelected ? AppTheme.profit : AppTheme.warning)).opacity(0.14))
                                .foregroundStyle(noneSelected ? AppTheme.loss : (allSelected ? AppTheme.profit : AppTheme.warning))
                                .clipShape(Capsule())
                            
                            Spacer()
                            
                            Button(noneSelected ? "Include" : "Ignore") {
                                if noneSelected {
                                    cat.passiveTransactionTypes = Set(availableTypes.map { $0.id })
                                } else {
                                    cat.passiveTransactionTypes = []
                                }
                                try? modelContext.save()
                            }
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(noneSelected ? AppTheme.accent : AppTheme.loss)
                            .textCase(nil)
                        }
                    }
                }
            }
            .navigationTitle("Passive Income Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        try? modelContext.save()
                        dismiss()
                    }
                    .bold()
                }
            }
            .onAppear {
                if cachedTypesByCategory.isEmpty {
                    var map: [PersistentIdentifier: [(id: String, name: String, icon: String)]] = [:]
                    for cat in configurableCategories {
                        map[cat.persistentModelID] = cat.allowedPassiveTransactionTypes(includeExistingTransactions: true)
                    }
                    cachedTypesByCategory = map
                }
            }
            .onDisappear {
                try? modelContext.save()
            }
        }
    }
}
