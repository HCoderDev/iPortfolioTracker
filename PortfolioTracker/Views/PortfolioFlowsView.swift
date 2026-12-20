//
//  PortfolioFlowsView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct PortfolioFlowsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Category.name) private var categories: [Category]
    @Query private var transactions: [AssetTransaction]
    @Query(sort: \Currency.code) private var currencies: [Currency]
    
    enum PeriodType: String, CaseIterable, Identifiable {
        case monthly = "Monthly"
        case yearly = "Yearly"
        case lifetime = "Lifetime"
        case custom = "Custom"
        var id: String { self.rawValue }
    }
    
    @State private var selectedPeriodType: PeriodType = .monthly
    @State private var selectedYear: Int = Calendar.current.component(.year, from: Date())
    @State private var selectedMonth: Int = Calendar.current.component(.month, from: Date())
    @State private var customStartDate: Date = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    @State private var customEndDate: Date = Date()
    @State private var displayInINR: Bool = true
    
    private func transactionRate(for tx: AssetTransaction) -> Double {
        guard displayInINR else { return 1.0 }
        guard let cat = tx.asset?.category else { return 1.0 }
        if cat.currencyCode == "INR" { return 1.0 }
        if let txRate = tx.inrExchangeRate { return txRate }
        return PortfolioMetrics.currentInrExchangeRate(for: cat, currencies: currencies)
    }
    
    private var startingYear: Int {
        let txYears = transactions
            .filter { $0.asset?.holdingType.isNonUnitized == false }
            .map { Calendar.current.component(.year, from: $0.date) }
        return txYears.min() ?? Calendar.current.component(.year, from: Date())
    }
    
    private var currentYear: Int {
        Calendar.current.component(.year, from: Date())
    }
    
    // Set of category IDs that are expanded
    @State private var expandedCategories: Set<PersistentIdentifier> = []
    
    // Available years based on transactions, fallback to recent years
    var availableYears: [Int] {
        let txYears = transactions
            .filter { $0.asset?.holdingType.isNonUnitized == false }
            .map { Calendar.current.component(.year, from: $0.date) }
        let currentYear = Calendar.current.component(.year, from: Date())
        var uniqueYears = Set(txYears)
        uniqueYears.insert(currentYear)
        return uniqueYears.sorted(by: >)
    }
    
    var months: [Int] {
        Array(1...12)
    }
    
    func monthName(for number: Int) -> String {
        let formatter = DateFormatter()
        return formatter.monthSymbols[number - 1]
    }
    
    private var unclassifiedSellTransactions: [AssetTransaction] {
        transactions.filter { tx in
            tx.asset?.holdingType.isNonUnitized == false &&
            (tx.type == .sell || tx.isSellOrWithdrawal) &&
            tx.type != .dividend &&
            !tx.rawType.uppercased().contains("DIVIDEND") &&
            tx.isReinvested == nil
        }.sorted(by: { $0.date > $1.date })
    }
    
    // Structure to hold flows & trade count data
    struct FlowItem: Identifiable {
        let id: String
        let name: String
        let invested: Double
        let newInvested: Double
        let rebalanced: Double
        let withdrawn: Double
        let netFlow: Double
        let buyCount: Int
        let sellCount: Int
        let rebalancedSellCount: Int
        let divCount: Int
    }
    
    struct CategoryFlow: Identifiable {
        let id: PersistentIdentifier
        let category: Category
        let invested: Double
        let newInvested: Double
        let rebalanced: Double
        let withdrawn: Double
        let netFlow: Double
        let buyCount: Int
        let sellCount: Int
        let rebalancedSellCount: Int
        let divCount: Int
        let assetFlows: [FlowItem]
    }
    
    struct YearlyFlowRow: Identifiable {
        let id: PersistentIdentifier
        let name: String
        let currencyCode: String
        let monthlyInflows: [Int: Double] // Fresh new inflows
        let monthlyRebalanced: [Int: Double] // Rebalanced amounts
        let monthlyTradeCounts: [Int: (buy: Int, sell: Int, rebal: Int)]
        let yearTotal: Double // Total new inflows
        let yearRebalancedTotal: Double // Total rebalanced
        let yearBuyCount: Int
        let yearSellCount: Int
        let yearRebalCount: Int
        let assetRows: [YearlyAssetFlowRow]
    }
    
    struct YearlyAssetFlowRow: Identifiable {
        let id: String
        let name: String
        let monthlyInflows: [Int: Double] // Fresh new inflows
        let monthlyRebalanced: [Int: Double] // Rebalanced amounts
        let monthlyTradeCounts: [Int: (buy: Int, sell: Int, rebal: Int)]
        let yearTotal: Double // Total new inflows
        let yearRebalancedTotal: Double // Total rebalanced
        let yearBuyCount: Int
        let yearSellCount: Int
        let yearRebalCount: Int
    }
    
    struct LifetimeFlowRow: Identifiable {
        let id: PersistentIdentifier
        let name: String
        let currencyCode: String
        let yearlyNetFlows: [Int: Double]
        let yearlyRebalanced: [Int: Double]
        let yearlyTradeCounts: [Int: (buy: Int, sell: Int, rebal: Int)]
        let overallNetFlow: Double
        let overallRebalanced: Double
        let overallBuyCount: Int
        let overallSellCount: Int
        let overallRebalCount: Int
        let assetRows: [LifetimeAssetFlowRow]
    }
    
    struct LifetimeAssetFlowRow: Identifiable {
        let id: String
        let name: String
        let yearlyNetFlows: [Int: Double]
        let yearlyRebalanced: [Int: Double]
        let yearlyTradeCounts: [Int: (buy: Int, sell: Int, rebal: Int)]
        let overallNetFlow: Double
        let overallRebalanced: Double
        let overallBuyCount: Int
        let overallSellCount: Int
        let overallRebalCount: Int
    }
    
    private let headerHeight: CGFloat = 40
    private let categoryRowHeight: CGFloat = 52
    private let assetRowHeight: CGFloat = 44
    private let leftColumnWidth: CGFloat = 110
    private let rightColumnWidth: CGFloat = 85
    private let scrollCellWidth: CGFloat = 65
    
    private func monthAbbrev(_ month: Int) -> String {
        let formatter = DateFormatter()
        return formatter.shortMonthSymbols[month - 1]
    }
    
    private var lifetimeFlowsData: [LifetimeFlowRow] {
        let calendar = Calendar.current
        var rows: [LifetimeFlowRow] = []
        let start = startingYear
        let end = currentYear
        let yearsRange = Array(start...end)
        
        for category in categories {
            var categoryYearlyNet: [Int: Double] = [:]
            var categoryYearlyRebalanced: [Int: Double] = [:]
            var categoryYearlyCounts: [Int: (buy: Int, sell: Int, rebal: Int)] = [:]
            var assetRows: [LifetimeAssetFlowRow] = []
            
            let categoryTx = transactions.filter { tx in
                tx.asset?.category?.persistentModelID == category.persistentModelID &&
                tx.asset?.holdingType.isNonUnitized == false
            }
            
            let assetsInCat = Dictionary(grouping: categoryTx.compactMap { $0.asset }, by: { $0.persistentModelID }).values.compactMap { $0.first }
            for asset in assetsInCat.sorted(by: { $0.name < $1.name }) {
                var assetYearlyNet: [Int: Double] = [:]
                var assetYearlyRebalanced: [Int: Double] = [:]
                var assetYearlyCounts: [Int: (buy: Int, sell: Int, rebal: Int)] = [:]
                let assetTx = categoryTx.filter { $0.asset?.persistentModelID == asset.persistentModelID }
                
                var assetTotalBuyCount = 0
                var assetTotalSellCount = 0
                var assetTotalRebalCount = 0
                var assetOverallRebalanced = 0.0
                
                for year in yearsRange {
                    let yearTx = assetTx.filter { calendar.component(.year, from: $0.date) == year }
                    var invested = 0.0
                    var rebalanced = 0.0
                    var withdrawn = 0.0
                    var buyCount = 0
                    var sellCount = 0
                    var rebalCount = 0
                    
                    for tx in yearTx {
                        let amount = tx.units * tx.pricePerUnit * transactionRate(for: tx)
                        if tx.type == TransactionType.buy {
                            invested += amount
                            buyCount += 1
                        } else if tx.type == TransactionType.sell {
                            sellCount += 1
                            if tx.isCapitalReinvested {
                                rebalanced += amount
                                rebalCount += 1
                            } else {
                                withdrawn += amount
                            }
                        }
                    }
                    let newInvested = max(0.0, invested - rebalanced)
                    assetYearlyNet[year] = newInvested - withdrawn
                    assetYearlyRebalanced[year] = rebalanced
                    assetYearlyCounts[year] = (buyCount, sellCount, rebalCount)
                    assetTotalBuyCount += buyCount
                    assetTotalSellCount += sellCount
                    assetTotalRebalCount += rebalCount
                    assetOverallRebalanced += rebalanced
                }
                
                let assetOverallBuys = assetTx.filter { $0.type == .buy }.reduce(0.0) { $0 + ($1.units * $1.pricePerUnit * transactionRate(for: $1)) }
                let assetOverallCashedOut = assetTx.filter { $0.type == .sell && !$0.isCapitalReinvested }.reduce(0.0) { $0 + ($1.units * $1.pricePerUnit * transactionRate(for: $1)) }
                let assetOverallNewInvested = max(0.0, assetOverallBuys - assetOverallRebalanced)
                let assetOverallNet = assetOverallNewInvested - assetOverallCashedOut
                
                if assetOverallNet != 0 || (assetTotalBuyCount + assetTotalSellCount) > 0 {
                    assetRows.append(LifetimeAssetFlowRow(
                        id: "\(asset.persistentModelID)",
                        name: asset.name,
                        yearlyNetFlows: assetYearlyNet,
                        yearlyRebalanced: assetYearlyRebalanced,
                        yearlyTradeCounts: assetYearlyCounts,
                        overallNetFlow: assetOverallNet,
                        overallRebalanced: assetOverallRebalanced,
                        overallBuyCount: assetTotalBuyCount,
                        overallSellCount: assetTotalSellCount,
                        overallRebalCount: assetTotalRebalCount
                    ))
                }
            }
            
            var catTotalBuyCount = 0
            var catTotalSellCount = 0
            var catTotalRebalCount = 0
            var catOverallRebalanced = 0.0
            
            for year in yearsRange {
                let yearTx = categoryTx.filter { calendar.component(.year, from: $0.date) == year }
                var invested = 0.0
                var rebalanced = 0.0
                var withdrawn = 0.0
                var buyCount = 0
                var sellCount = 0
                var rebalCount = 0
                
                for tx in yearTx {
                    let amount = tx.units * tx.pricePerUnit * transactionRate(for: tx)
                    if tx.type == .buy {
                        invested += amount
                        buyCount += 1
                    } else if tx.type == .sell {
                        sellCount += 1
                        if tx.isCapitalReinvested {
                            rebalanced += amount
                            rebalCount += 1
                        } else {
                            withdrawn += amount
                        }
                    }
                }
                let newInvested = max(0.0, invested - rebalanced)
                categoryYearlyNet[year] = newInvested - withdrawn
                categoryYearlyRebalanced[year] = rebalanced
                categoryYearlyCounts[year] = (buyCount, sellCount, rebalCount)
                catTotalBuyCount += buyCount
                catTotalSellCount += sellCount
                catTotalRebalCount += rebalCount
                catOverallRebalanced += rebalanced
            }
            
            let catOverallBuys = categoryTx.filter { $0.type == .buy }.reduce(0.0) { $0 + ($1.units * $1.pricePerUnit * transactionRate(for: $1)) }
            let catOverallCashedOut = categoryTx.filter { $0.type == .sell && !$0.isCapitalReinvested }.reduce(0.0) { $0 + ($1.units * $1.pricePerUnit * transactionRate(for: $1)) }
            let catOverallNewInvested = max(0.0, catOverallBuys - catOverallRebalanced)
            let categoryOverallNet = catOverallNewInvested - catOverallCashedOut
            
            if categoryOverallNet != 0 || !assetRows.isEmpty || (catTotalBuyCount + catTotalSellCount) > 0 {
                rows.append(LifetimeFlowRow(
                    id: category.persistentModelID,
                    name: category.name,
                    currencyCode: category.currencyCode,
                    yearlyNetFlows: categoryYearlyNet,
                    yearlyRebalanced: categoryYearlyRebalanced,
                    yearlyTradeCounts: categoryYearlyCounts,
                    overallNetFlow: categoryOverallNet,
                    overallRebalanced: catOverallRebalanced,
                    overallBuyCount: catTotalBuyCount,
                    overallSellCount: catTotalSellCount,
                    overallRebalCount: catTotalRebalCount,
                    assetRows: assetRows
                ))
            }
        }
        
        return rows
    }
    
    private var yearlyFlowsData: [YearlyFlowRow] {
        let calendar = Calendar.current
        var rows: [YearlyFlowRow] = []
        
        for category in categories {
            var categoryMonthly: [Int: Double] = [:]
            var categoryMonthlyRebalanced: [Int: Double] = [:]
            var categoryMonthlyCounts: [Int: (buy: Int, sell: Int, rebal: Int)] = [:]
            var assetRows: [YearlyAssetFlowRow] = []
            
            let yearTx = transactions.filter { tx in
                calendar.component(.year, from: tx.date) == selectedYear &&
                tx.asset?.category?.persistentModelID == category.persistentModelID &&
                tx.asset?.holdingType.isNonUnitized == false
            }
            
            let assetsInCat = Dictionary(grouping: yearTx.compactMap { $0.asset }, by: { $0.persistentModelID }).values.compactMap { $0.first }
            for asset in assetsInCat.sorted(by: { $0.name < $1.name }) {
                var assetMonthly: [Int: Double] = [:]
                var assetMonthlyRebalanced: [Int: Double] = [:]
                var assetMonthlyCounts: [Int: (buy: Int, sell: Int, rebal: Int)] = [:]
                let assetTx = yearTx.filter { $0.asset?.persistentModelID == asset.persistentModelID }
                
                var assetYearBuy = 0
                var assetYearSell = 0
                var assetYearRebal = 0
                
                for month in 1...12 {
                    let monthBuys = assetTx.filter { calendar.component(.month, from: $0.date) == month && $0.type == .buy }
                    let monthSells = assetTx.filter { calendar.component(.month, from: $0.date) == month && $0.type == .sell }
                    let monthRebalSells = monthSells.filter { $0.isCapitalReinvested }
                    
                    let buyAmount = monthBuys.reduce(0.0) { $0 + ($1.units * $1.pricePerUnit * transactionRate(for: $1)) }
                    let rebalAmount = monthRebalSells.reduce(0.0) { $0 + ($1.units * $1.pricePerUnit * transactionRate(for: $1)) }
                    let newInflow = max(0.0, buyAmount - rebalAmount)
                    
                    assetMonthly[month] = newInflow
                    assetMonthlyRebalanced[month] = rebalAmount
                    assetMonthlyCounts[month] = (monthBuys.count, monthSells.count, monthRebalSells.count)
                    
                    assetYearBuy += monthBuys.count
                    assetYearSell += monthSells.count
                    assetYearRebal += monthRebalSells.count
                }
                
                let assetTotal = assetMonthly.values.reduce(0.0, +)
                let assetRebalTotal = assetMonthlyRebalanced.values.reduce(0.0, +)
                if assetTotal > 0 || assetRebalTotal > 0 || (assetYearBuy + assetYearSell) > 0 {
                    assetRows.append(YearlyAssetFlowRow(
                        id: "\(asset.persistentModelID)",
                        name: asset.name,
                        monthlyInflows: assetMonthly,
                        monthlyRebalanced: assetMonthlyRebalanced,
                        monthlyTradeCounts: assetMonthlyCounts,
                        yearTotal: assetTotal,
                        yearRebalancedTotal: assetRebalTotal,
                        yearBuyCount: assetYearBuy,
                        yearSellCount: assetYearSell,
                        yearRebalCount: assetYearRebal
                    ))
                }
            }
            
            var catYearBuy = 0
            var catYearSell = 0
            var catYearRebal = 0
            
            for month in 1...12 {
                let monthBuys = yearTx.filter { calendar.component(.month, from: $0.date) == month && $0.type == .buy }
                let monthSells = yearTx.filter { calendar.component(.month, from: $0.date) == month && $0.type == .sell }
                let monthRebalSells = monthSells.filter { $0.isCapitalReinvested }
                
                let buyAmount = monthBuys.reduce(0.0) { $0 + ($1.units * $1.pricePerUnit * transactionRate(for: $1)) }
                let rebalAmount = monthRebalSells.reduce(0.0) { $0 + ($1.units * $1.pricePerUnit * transactionRate(for: $1)) }
                let newInflow = max(0.0, buyAmount - rebalAmount)
                
                categoryMonthly[month] = newInflow
                categoryMonthlyRebalanced[month] = rebalAmount
                categoryMonthlyCounts[month] = (monthBuys.count, monthSells.count, monthRebalSells.count)
                
                catYearBuy += monthBuys.count
                catYearSell += monthSells.count
                catYearRebal += monthRebalSells.count
            }
            
            let categoryTotal = categoryMonthly.values.reduce(0.0, +)
            let categoryRebalTotal = categoryMonthlyRebalanced.values.reduce(0.0, +)
            if categoryTotal > 0 || categoryRebalTotal > 0 || !assetRows.isEmpty || (catYearBuy + catYearSell) > 0 {
                rows.append(YearlyFlowRow(
                    id: category.persistentModelID,
                    name: category.name,
                    currencyCode: category.currencyCode,
                    monthlyInflows: categoryMonthly,
                    monthlyRebalanced: categoryMonthlyRebalanced,
                    monthlyTradeCounts: categoryMonthlyCounts,
                    yearTotal: categoryTotal,
                    yearRebalancedTotal: categoryRebalTotal,
                    yearBuyCount: catYearBuy,
                    yearSellCount: catYearSell,
                    yearRebalCount: catYearRebal,
                    assetRows: assetRows
                ))
            }
        }
        
        return rows
    }
    
    // Computed flows & trade counts based on selections
    private var flowsData: (
        categories: [CategoryFlow],
        totalInvested: Double,
        totalNewInflow: Double,
        totalRebalanced: Double,
        totalWithdrawn: Double,
        totalNetFlow: Double,
        totalBuyCount: Int,
        totalSellCount: Int,
        totalRebalancedCount: Int,
        unclassifiedCount: Int,
        totalDivCount: Int
    ) {
        var categoryFlows: [CategoryFlow] = []
        var totalInvested = 0.0
        var totalRebalanced = 0.0
        var totalWithdrawn = 0.0
        var totalBuyCount = 0
        var totalSellCount = 0
        var totalRebalancedCount = 0
        var totalDivCount = 0
        
        let calendar = Calendar.current
        
        // Filter transactions for chosen period
        let filteredTransactions = transactions.filter { tx in
            if tx.asset?.holdingType.isNonUnitized == true {
                return false
            }
            if selectedPeriodType == .lifetime {
                return true
            }
            if selectedPeriodType == .custom {
                let startOfDay = calendar.startOfDay(for: customStartDate)
                let endOfDay = calendar.date(bySettingHour: 23, minute: 59, second: 59, of: customEndDate) ?? customEndDate
                return tx.date >= startOfDay && tx.date <= endOfDay
            }
            let year = calendar.component(.year, from: tx.date)
            if selectedPeriodType == .yearly {
                return year == selectedYear
            } else {
                let month = calendar.component(.month, from: tx.date)
                return year == selectedYear && month == selectedMonth
            }
        }
        
        let unclassifiedCount = filteredTransactions.filter { ($0.type == .sell || $0.isSellOrWithdrawal) && $0.type != .dividend && !$0.rawType.uppercased().contains("DIVIDEND") && $0.isReinvested == nil }.count
        
        for category in categories {
            var categoryInvested = 0.0
            var categoryRebalanced = 0.0
            var categoryWithdrawn = 0.0
            var categoryBuy = 0
            var categorySell = 0
            var categoryRebal = 0
            var categoryDiv = 0
            var assetFlows: [FlowItem] = []
            
            let categoryTx = filteredTransactions.filter { $0.asset?.category?.persistentModelID == category.persistentModelID }
            let assetsInCat = Dictionary(grouping: categoryTx.compactMap { $0.asset }, by: { $0.persistentModelID }).values.compactMap { $0.first }
            
            for asset in assetsInCat.sorted(by: { $0.name < $1.name }) {
                let assetTx = categoryTx.filter { $0.asset?.persistentModelID == asset.persistentModelID }
                
                var assetInvested = 0.0
                var assetRebalanced = 0.0
                var assetWithdrawn = 0.0
                var assetBuy = 0
                var assetSell = 0
                var assetRebal = 0
                var assetDiv = 0
                
                for tx in assetTx {
                    let amount = tx.units * tx.pricePerUnit * transactionRate(for: tx)
                    switch tx.type {
                    case .buy:
                        assetInvested += amount
                        assetBuy += 1
                    case .sell:
                        assetSell += 1
                        if tx.isCapitalReinvested {
                            assetRebalanced += amount
                            assetRebal += 1
                        } else {
                            assetWithdrawn += amount
                        }
                    case .dividend:
                        assetDiv += 1
                    }
                }
                
                let assetNewInvested = max(0.0, assetInvested - assetRebalanced)
                let assetNetFlow = assetNewInvested - assetWithdrawn
                
                if assetInvested > 0 || assetRebalanced > 0 || assetWithdrawn > 0 || (assetBuy + assetSell) > 0 {
                    assetFlows.append(FlowItem(
                        id: "\(asset.persistentModelID)",
                        name: asset.name,
                        invested: assetInvested,
                        newInvested: assetNewInvested,
                        rebalanced: assetRebalanced,
                        withdrawn: assetWithdrawn,
                        netFlow: assetNetFlow,
                        buyCount: assetBuy,
                        sellCount: assetSell,
                        rebalancedSellCount: assetRebal,
                        divCount: assetDiv
                    ))
                }
            }
            
            for tx in categoryTx {
                let amount = tx.units * tx.pricePerUnit * transactionRate(for: tx)
                switch tx.type {
                case .buy:
                    categoryInvested += amount
                    categoryBuy += 1
                case .sell:
                    categorySell += 1
                    if tx.isCapitalReinvested {
                        categoryRebalanced += amount
                        categoryRebal += 1
                    } else {
                        categoryWithdrawn += amount
                    }
                case .dividend:
                    categoryDiv += 1
                }
            }
            
            let categoryNewInvested = max(0.0, categoryInvested - categoryRebalanced)
            let categoryNetFlow = categoryNewInvested - categoryWithdrawn
            
            if categoryInvested > 0 || categoryRebalanced > 0 || categoryWithdrawn > 0 || !assetFlows.isEmpty || (categoryBuy + categorySell) > 0 {
                categoryFlows.append(CategoryFlow(
                    id: category.persistentModelID,
                    category: category,
                    invested: categoryInvested,
                    newInvested: categoryNewInvested,
                    rebalanced: categoryRebalanced,
                    withdrawn: categoryWithdrawn,
                    netFlow: categoryNetFlow,
                    buyCount: categoryBuy,
                    sellCount: categorySell,
                    rebalancedSellCount: categoryRebal,
                    divCount: categoryDiv,
                    assetFlows: assetFlows
                ))
                
                totalInvested += categoryInvested
                totalRebalanced += categoryRebalanced
                totalWithdrawn += categoryWithdrawn
                totalBuyCount += categoryBuy
                totalSellCount += categorySell
                totalRebalancedCount += categoryRebal
                totalDivCount += categoryDiv
            }
        }
        
        let totalNewInflow = categoryFlows.reduce(0.0) { $0 + $1.newInvested }
        let totalNetFlow = totalNewInflow - totalWithdrawn
        
        return (
            categoryFlows,
            totalInvested,
            totalNewInflow,
            totalRebalanced,
            totalWithdrawn,
            totalNetFlow,
            totalBuyCount,
            totalSellCount,
            totalRebalancedCount,
            unclassifiedCount,
            totalDivCount
        )
    }
    
    @State private var showCopiedToast: Bool = false
    
    private func generateLLMPromptText() -> String {
        let periodName: String = {
            switch selectedPeriodType {
            case .monthly: return "\(monthName(for: selectedMonth)) \(selectedYear)"
            case .yearly: return "Year \(selectedYear)"
            case .lifetime: return "Lifetime (\(startingYear) - \(currentYear))"
            case .custom: return "\(customStartDate.formatted(date: .abbreviated, time: .omitted)) - \(customEndDate.formatted(date: .abbreviated, time: .omitted))"
            }
        }()
        
        let currencySymbol = displayInINR ? "₹" : ""
        let data = flowsData
        
        var prompt = """
        # Portfolio Investment Inflows & Cash Flow Analysis Request
        
        **Period**: \(periodName)
        **Display Currency**: \(displayInINR ? "INR (₹)" : "Native Asset Currency")
        
        ## 1. Summary Overview
        - **Total Capital Invested**: \(currencySymbol)\(data.totalInvested.formattedComma)
        - **New Investment Inflow (Fresh Capital)**: \(currencySymbol)\(data.totalNewInflow.formattedComma)
        - **Capital Rebalanced**: \(currencySymbol)\(data.totalRebalanced.formattedComma) (Excluded from Buy Inflow)
        - **Total Capital Withdrawn (Cashed Out)**: \(currencySymbol)\(data.totalWithdrawn.formattedComma)
        - **Net Cash Flow**: \(currencySymbol)\(data.totalNetFlow.formattedComma)
        - **Total Trade Activity**: \(data.totalBuyCount) BUYs, \(data.totalSellCount) SELLs (\(data.totalRebalancedCount) Rebalanced), \(data.totalDivCount) Dividend Entries
        
        ## 2. Category & Asset Inflow Breakdown
        """
        
        if selectedPeriodType == .monthly || selectedPeriodType == .custom {
            for catFlow in data.categories {
                prompt += "\n\n### Category: \(catFlow.category.name)"
                prompt += "\n- Net Category Inflow: \(currencySymbol)\(catFlow.netFlow.formattedComma) (\(catFlow.buyCount) B, \(catFlow.sellCount) S, \(catFlow.divCount) D)"
                for assetFlow in catFlow.assetFlows {
                    prompt += "\n  • \(assetFlow.name): Net \(currencySymbol)\(assetFlow.netFlow.formattedComma) (Invested \(currencySymbol)\(assetFlow.invested.formattedComma), Withdrawn \(currencySymbol)\(assetFlow.withdrawn.formattedComma)) [\(assetFlow.buyCount)B / \(assetFlow.sellCount)S]"
                }
            }
        } else if selectedPeriodType == .yearly {
            let yearlyRows = yearlyFlowsData
            for row in yearlyRows {
                prompt += "\n\n### Category: \(row.name)"
                prompt += "\n- Annual Total Net Flow: \(currencySymbol)\(row.yearTotal.formattedComma) (\(row.yearBuyCount) B, \(row.yearSellCount) S)"
                for aRow in row.assetRows {
                    prompt += "\n  • \(aRow.name): Net \(currencySymbol)\(aRow.yearTotal.formattedComma) [\(aRow.yearBuyCount)B / \(aRow.yearSellCount)S]"
                }
            }
        } else {
            let lifetimeRows = lifetimeFlowsData
            for row in lifetimeRows {
                prompt += "\n\n### Category: \(row.name)"
                prompt += "\n- Lifetime Net Capital Deployed: \(currencySymbol)\(row.overallNetFlow.formattedComma) (\(row.overallBuyCount) B, \(row.overallSellCount) S)"
                for aRow in row.assetRows {
                    prompt += "\n  • \(aRow.name): Net \(currencySymbol)\(aRow.overallNetFlow.formattedComma) [\(aRow.overallBuyCount)B / \(aRow.overallSellCount)S]"
                }
            }
        }
        
        prompt += """
        
        ---
        ## 3. Request for AI Portfolio Feedback
        Based on the cash flow and investment inflow data above:
        1. **Dollar Cost Averaging & Capital Deployment Discipline**: Evaluate if my capital deployment pacing and DCA consistency are effective.
        2. **Category & Asset Concentration**: Identify any potential over-concentration risks or erratic buying/selling behavior.
        3. **3 Actionable Portfolio Recommendations**: Provide 3 high-value, actionable feedback points to optimize future capital allocation.
        """
        
        return prompt
    }
    
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                    // Period Selector Card
                    VStack(spacing: 12) {
                        HStack {
                            Text("CURRENCY DISPLAY")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        
                        Picker("Currency Display", selection: $displayInINR) {
                            Text("INR (₹) Default").tag(true)
                            Text("Native Currency").tag(false)
                        }
                        .pickerStyle(.segmented)
                        
                        Divider()
                        
                        Picker("Period Type", selection: $selectedPeriodType) {
                            ForEach(PeriodType.allCases) { type in
                                Text(type.rawValue).tag(type)
                            }
                        }
                        .pickerStyle(.segmented)
                        
                        if selectedPeriodType == .monthly || selectedPeriodType == .yearly {
                            HStack(spacing: 12) {
                                // Year Selector
                                Menu {
                                    Picker("Year", selection: $selectedYear) {
                                        ForEach(availableYears, id: \.self) { year in
                                            Text(String(year)).tag(year)
                                        }
                                    }
                                } label: {
                                    HStack {
                                        Text("Year: \(String(selectedYear))")
                                            .font(.system(size: 13, weight: .semibold))
                                        Image(systemName: "chevron.down")
                                            .font(.caption2)
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 6)
                                    .background(AppTheme.accent)
                                    .clipShape(Capsule())
                                }
                                
                                // Month Selector (if monthly)
                                if selectedPeriodType == .monthly {
                                    Menu {
                                        Picker("Month", selection: $selectedMonth) {
                                            ForEach(months, id: \.self) { month in
                                                Text(monthName(for: month)).tag(month)
                                            }
                                        }
                                    } label: {
                                        HStack {
                                            Text(monthName(for: selectedMonth))
                                                .font(.system(size: 13, weight: .semibold))
                                            Image(systemName: "chevron.down")
                                                .font(.caption2)
                                        }
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 6)
                                        .background(AppTheme.accentSecondary)
                                        .clipShape(Capsule())
                                    }
                                }
                            }
                        } else if selectedPeriodType == .custom {
                            HStack(spacing: 16) {
                                HStack(spacing: 8) {
                                    Text("From:")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    DatePicker("", selection: $customStartDate, displayedComponents: .date)
                                        .labelsHidden()
                                }
                                
                                HStack(spacing: 8) {
                                    Text("To:")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    DatePicker("", selection: $customEndDate, displayedComponents: .date)
                                        .labelsHidden()
                                }
                                Spacer()
                            }
                            .padding(.top, 2)
                        }
                    }
                    .modifier(AppTheme.cardStyle())
                    .padding(.horizontal, 20)
                    
                    let data = flowsData
                    let currencyPrefix = displayInINR ? "₹" : ""
                    
                    // Comprehensive Combined Summary Card (Amounts + Trade Activity)
                    VStack(spacing: 14) {
                        HStack {
                            Text(selectedPeriodType == .monthly
                                 ? "Summary & Activity for \(monthName(for: selectedMonth)) \(selectedYear)"
                                 : (selectedPeriodType == .yearly
                                    ? "Summary & Activity for \(selectedYear)"
                                    : (selectedPeriodType == .lifetime
                                       ? "Lifetime Summary (\(startingYear) - \(currentYear))"
                                       : "Custom Period Summary (\(customStartDate.formatted(date: .abbreviated, time: .omitted)) - \(customEndDate.formatted(date: .abbreviated, time: .omitted)))")))
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.primary)
                            
                            Spacer()
                            
                            Button(action: {
                                let promptText = generateLLMPromptText()
                                UIPasteboard.general.string = promptText
                                withAnimation {
                                    showCopiedToast = true
                                }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                                    withAnimation {
                                        showCopiedToast = false
                                    }
                                }
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "doc.on.doc.fill")
                                        .font(.system(size: 10, weight: .bold))
                                    Text("Copy LLM Prompt")
                                        .font(.system(size: 10, weight: .bold))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(AppTheme.accent)
                                .clipShape(Capsule())
                            }
                        }
                    
                    // Cash Flow Amounts Row
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("New Inflows")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(currencyPrefix)\(data.totalNewInflow.formattedCompact(currencyCode: displayInINR ? "INR" : "USD"))")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AppTheme.accent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                        }
                        Spacer()
                        if data.totalRebalanced > 0 {
                            VStack(alignment: .center, spacing: 4) {
                                HStack(spacing: 3) {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                        .font(.system(size: 9))
                                    Text("Rebalanced")
                                }
                                .font(.caption)
                                .foregroundStyle(.purple)
                                
                                Text("\(currencyPrefix)\(data.totalRebalanced.formattedCompact(currencyCode: displayInINR ? "INR" : "USD"))")
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.purple)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.65)
                            }
                            Spacer()
                        }
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("Total Withdrawn")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(currencyPrefix)\(data.totalWithdrawn.formattedCompact(currencyCode: displayInINR ? "INR" : "USD"))")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AppTheme.loss)
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                        }
                    }
                    
                    HStack {
                        Text("Net Cash Inflow (New - Withdrawn)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        GainLossBadge(value: data.totalNetFlow, percentage: nil, isCompact: false)
                    }
                    
                    Divider()
                    
                    // Trade Activity & Hold Discipline Row
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Trade Transactions")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(data.totalBuyCount) BUY · \(data.totalSellCount) SELL (\(data.totalRebalancedCount) Rebalanced) · \(data.totalDivCount) DIV")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.primary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Hold Discipline")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            
                            let totalTrades = data.totalBuyCount + data.totalSellCount
                            let buyPct = totalTrades > 0 ? (Double(data.totalBuyCount) / Double(totalTrades)) * 100.0 : 100.0
                            Text(data.totalSellCount == 0
                                 ? "100% BUY (0 Sales)"
                                 : "\(buyPct.formatted2)% BUY (\(data.totalSellCount) Sales)")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(buyPct >= 70 ? AppTheme.profit : AppTheme.warning)
                        }
                    }
                }
                .modifier(AppTheme.cardStyle())
                .padding(.horizontal, 20)

                // Unclassified Sell Transactions Interactive Card
                if !unclassifiedSellTransactions.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "questionmark.circle.fill")
                                .foregroundStyle(Color.orange)
                            Text("\(unclassifiedSellTransactions.count) Sell Transaction(s) Need Reinvestment Status")
                                .font(.subheadline)
                                .fontWeight(.bold)
                        }
                        Text("Specify whether sale capital was reinvested (rebalanced) so Inflows show fresh capital accurately.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        
                        ForEach(unclassifiedSellTransactions.prefix(4)) { tx in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tx.asset?.name ?? "Asset")
                                        .font(.caption).fontWeight(.semibold)
                                    Text("\(tx.date.formatted(date: .abbreviated, time: .omitted)) · \(displayInINR ? "₹" : "")\((tx.amount * transactionRate(for: tx)).formattedComma)")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Reinvest") {
                                    withAnimation {
                                        tx.isReinvested = true
                                    }
                                }
                                .font(.caption2.bold())
                                .buttonStyle(.borderedProminent)
                                .tint(.purple)
                                .controlSize(.mini)
                                
                                Button("Cash Out") {
                                    withAnimation {
                                        tx.isReinvested = false
                                    }
                                }
                                .font(.caption2.bold())
                                .buttonStyle(.bordered)
                                .tint(.secondary)
                                .controlSize(.mini)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(14)
                    .background(Color.orange.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.orange.opacity(0.3), lineWidth: 1))
                    .padding(.horizontal, 20)
                }


                
                // Flows & Trade Activity Breakdown

                if selectedPeriodType == .yearly {
                    let yearlyRows = yearlyFlowsData
                    if yearlyRows.isEmpty {
                        ContentUnavailableView(
                            "No Activity",
                            systemImage: "arrow.up.arrow.down.circle",
                            description: Text("No transactions logged in \(String(selectedYear)).")
                        )
                        .padding(.vertical, 40)
                    } else {
                        yearlyInflowGridView(rows: yearlyRows)
                    }
                } else if selectedPeriodType == .lifetime {
                    let lifetimeRows = lifetimeFlowsData
                    if lifetimeRows.isEmpty {
                        ContentUnavailableView(
                            "No Lifetime Activity",
                            systemImage: "arrow.up.arrow.down.circle",
                            description: Text("No lifetime transactions logged.")
                        )
                        .padding(.vertical, 40)
                    } else {
                        lifetimeInflowGridView(rows: lifetimeRows)
                    }
                } else {
                    if data.categories.isEmpty {
                        ContentUnavailableView(
                            selectedPeriodType == .custom ? "No Activity in Selected Range" : "No Activity",
                            systemImage: "arrow.up.arrow.down.circle",
                            description: Text(selectedPeriodType == .custom
                                ? "No investments, withdrawals, or trades logged between \(customStartDate.formatted(date: .abbreviated, time: .omitted)) and \(customEndDate.formatted(date: .abbreviated, time: .omitted))."
                                : "No investments, withdrawals, or trades logged in this period.")
                        )
                        .padding(.vertical, 40)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Breakdown by Category & Asset")
                                .font(.headline)
                                .padding(.horizontal)
                                .padding(.top, 8)
                            
                            ForEach(data.categories) { catFlow in
                                VStack(spacing: 0) {
                                    // Category Header Table Row
                                    Button {
                                        toggleCategory(catFlow.id)
                                    } label: {
                                        VStack(spacing: 8) {
                                            HStack {
                                                Text(catFlow.category.name)
                                                    .font(.headline)
                                                    .foregroundStyle(.primary)
                                                Text("(\(displayInINR ? "INR ₹" : catFlow.category.currencyCode))")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                Spacer()
                                                
                                                // Trade count badge on category row
                                                HStack(spacing: 4) {
                                                    Text("\(catFlow.buyCount)B / \(catFlow.sellCount)S")
                                                        .font(.caption2)
                                                        .fontWeight(.bold)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(catFlow.sellCount == 0 ? AppTheme.profit.opacity(0.12) : Color.orange.opacity(0.12))
                                                        .foregroundStyle(catFlow.sellCount == 0 ? AppTheme.profit : Color.orange)
                                                        .clipShape(Capsule())
                                                    
                                                    if catFlow.rebalanced > 0 {
                                                        HStack(spacing: 2) {
                                                            Image(systemName: "arrow.triangle.2.circlepath")
                                                                .font(.system(size: 8))
                                                            Text("Rebal")
                                                                .font(.system(size: 9, weight: .bold))
                                                        }
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 2)
                                                        .background(Color.purple.opacity(0.15))
                                                        .foregroundStyle(Color.purple)
                                                        .clipShape(Capsule())
                                                    }
                                                }
                                                
                                                Image(systemName: expandedCategories.contains(catFlow.id) ? "chevron.up" : "chevron.down")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            
                                            // 3-Column Amount & Trade Table
                                            HStack {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text("New Inflows")
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                    Text(catFlow.newInvested.formattedCompact(currencyCode: displayInINR ? "INR" : catFlow.category.currencyCode))
                                                        .font(.subheadline)
                                                        .fontWeight(.semibold)
                                                        .foregroundStyle(AppTheme.accent)
                                                        .lineLimit(1)
                                                        .minimumScaleFactor(0.7)
                                                    Text("\(catFlow.buyCount) Buy Txs")
                                                        .font(.system(size: 9, weight: .bold))
                                                        .foregroundStyle(AppTheme.profit)
                                                        .lineLimit(1)
                                                }
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                
                                                VStack(alignment: .center, spacing: 2) {
                                                    HStack(spacing: 2) {
                                                        Image(systemName: "arrow.triangle.2.circlepath")
                                                            .font(.system(size: 8))
                                                        Text("Rebalanced")
                                                    }
                                                    .font(.caption2)
                                                    .foregroundStyle(catFlow.rebalanced > 0 ? Color.purple : .secondary)
                                                    
                                                    Text(catFlow.rebalanced > 0 ? catFlow.rebalanced.formattedCompact(currencyCode: displayInINR ? "INR" : catFlow.category.currencyCode) : "-")
                                                        .font(.subheadline)
                                                        .fontWeight(.semibold)
                                                        .foregroundStyle(catFlow.rebalanced > 0 ? Color.purple : .secondary)
                                                        .lineLimit(1)
                                                        .minimumScaleFactor(0.7)
                                                    Text("\(catFlow.rebalancedSellCount) Rebal Sells")
                                                        .font(.system(size: 9, weight: .bold))
                                                        .foregroundStyle(catFlow.rebalancedSellCount > 0 ? Color.purple : .secondary)
                                                        .lineLimit(1)
                                                }
                                                .frame(maxWidth: .infinity, alignment: .center)
                                                
                                                VStack(alignment: .trailing, spacing: 2) {
                                                    Text("Withdrawn")
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                    Text(catFlow.withdrawn.formattedCompact(currencyCode: displayInINR ? "INR" : catFlow.category.currencyCode))
                                                        .font(.subheadline)
                                                        .fontWeight(.semibold)
                                                        .foregroundStyle(catFlow.withdrawn > 0 ? AppTheme.loss : .secondary)
                                                        .lineLimit(1)
                                                        .minimumScaleFactor(0.7)
                                                    Text("\(catFlow.sellCount - catFlow.rebalancedSellCount) Cashed Out")
                                                        .font(.system(size: 9, weight: .bold))
                                                        .foregroundStyle((catFlow.sellCount - catFlow.rebalancedSellCount) == 0 ? .secondary : AppTheme.loss)
                                                        .lineLimit(1)
                                                }
                                                .frame(maxWidth: .infinity, alignment: .trailing)
                                            }
                                        }
                                        .padding(16)
                                        .background(Color(.systemGray6))
                                    }
                                    .buttonStyle(.plain)
                                    
                                    // Collapsible Asset Table
                                    if expandedCategories.contains(catFlow.id) {
                                        VStack(spacing: 0) {
                                            Divider()
                                            
                                            HStack {
                                                Text("Asset Name")
                                                    .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                Text("New Inflow")
                                                    .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                                Text("Rebalanced")
                                                    .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                                Text("Withdrawn")
                                                    .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                                Text("Net Flow")
                                                    .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                            }
                                            .padding(.horizontal, 16).padding(.vertical, 8)
                                            .background(Color(.systemGray6).opacity(0.5))
                                            
                                            ForEach(catFlow.assetFlows) { assetFlow in
                                                Divider()
                                                HStack {
                                                    VStack(alignment: .leading, spacing: 2) {
                                                        Text(assetFlow.name)
                                                            .font(.footnote).fontWeight(.semibold).foregroundStyle(.primary)
                                                            .lineLimit(1)
                                                    }
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                    
                                                    VStack(alignment: .trailing, spacing: 2) {
                                                        Text(assetFlow.newInvested > 0 ? assetFlow.newInvested.formattedCompact(currencyCode: displayInINR ? "INR" : catFlow.category.currencyCode) : "-")
                                                            .font(.caption).foregroundStyle(assetFlow.newInvested > 0 ? AppTheme.accent : .secondary)
                                                            .lineLimit(1)
                                                            .minimumScaleFactor(0.7)
                                                        Text("\(assetFlow.buyCount)B")
                                                            .font(.system(size: 9, weight: .bold)).foregroundStyle(AppTheme.profit)
                                                            .lineLimit(1)
                                                    }
                                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                                    
                                                    VStack(alignment: .trailing, spacing: 2) {
                                                        Text(assetFlow.rebalanced > 0 ? assetFlow.rebalanced.formattedCompact(currencyCode: displayInINR ? "INR" : catFlow.category.currencyCode) : "-")
                                                            .font(.caption).foregroundStyle(assetFlow.rebalanced > 0 ? Color.purple : .secondary)
                                                            .lineLimit(1)
                                                            .minimumScaleFactor(0.7)
                                                        if assetFlow.rebalancedSellCount > 0 {
                                                            Text("\(assetFlow.rebalancedSellCount)R")
                                                                 .font(.system(size: 9, weight: .bold)).foregroundStyle(Color.purple)
                                                                .lineLimit(1)
                                                        }
                                                    }
                                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                                    
                                                    VStack(alignment: .trailing, spacing: 2) {
                                                        Text(assetFlow.withdrawn > 0 ? assetFlow.withdrawn.formattedCompact(currencyCode: displayInINR ? "INR" : catFlow.category.currencyCode) : "-")
                                                            .font(.caption).foregroundStyle(.secondary)
                                                            .lineLimit(1)
                                                            .minimumScaleFactor(0.7)
                                                        Text("\(assetFlow.sellCount - assetFlow.rebalancedSellCount)S")
                                                            .font(.system(size: 9, weight: .bold)).foregroundStyle((assetFlow.sellCount - assetFlow.rebalancedSellCount) == 0 ? .secondary : AppTheme.loss)
                                                            .lineLimit(1)
                                                    }
                                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                                    
                                                    VStack(alignment: .trailing, spacing: 2) {
                                                        Text(abs(assetFlow.netFlow).formattedCompact(currencyCode: displayInINR ? "INR" : catFlow.category.currencyCode))
                                                            .font(.caption).fontWeight(.bold)
                                                            .foregroundStyle(assetFlow.netFlow == 0 ? .secondary : (assetFlow.netFlow > 0 ? AppTheme.profit : AppTheme.loss))
                                                            .lineLimit(1)
                                                            .minimumScaleFactor(0.7)
                                                    }
                                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                                }
                                                .padding(.horizontal, 16).padding(.vertical, 10)
                                            }
                                        }
                                        .background(Color(.systemGray6).opacity(0.3))
                                        .transition(.move(edge: .top).combined(with: .opacity))
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16)
                                        .stroke(Color(.systemGray5), lineWidth: 1)
                                )
                                .padding(.horizontal)
                            }
                        }
                    }
                }
                
                Spacer(minLength: 40)
            }
            .padding(.vertical)
        }
        .overlay(alignment: .top) {
            if showCopiedToast {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Copied LLM Prompt to Clipboard!")
                        .font(.system(size: 13, weight: .bold))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(.systemBackground))
                .clipShape(Capsule())
                .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 5)
                .padding(.top, 10)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .navigationTitle("Flows & Trade Activity")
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
    
    // MARK: - Yearly Grid Components
    @ViewBuilder
    private func yearlyLeftColumn(rows: [YearlyFlowRow]) -> some View {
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
            
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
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
                }
            }
        }
    }

    @ViewBuilder
    private func yearlyMiddleGrid(rows: [YearlyFlowRow]) -> some View {
        ScrollView([.horizontal, .vertical], showsIndicators: true) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(months, id: \.self) { month in
                        Text(monthAbbrev(month))
                            .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                            .frame(width: scrollCellWidth, height: headerHeight)
                            .background(Color(.systemGray5))
                    }
                }
                
                Divider()
                
                ForEach(rows) { row in
                    HStack(spacing: 0) {
                        ForEach(months, id: \.self) { month in
                            let val = row.monthlyInflows[month] ?? 0.0
                            let rebal = row.monthlyRebalanced[month] ?? 0.0
                            let counts = row.monthlyTradeCounts[month] ?? (0, 0, 0)
                            
                            VStack(spacing: 1) {
                                Text(val > 0 ? val.formattedCompact : (rebal > 0 ? "-" : "-"))
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(val > 0 ? Color.primary : Color.gray)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                
                                if rebal > 0 {
                                    Text("R: \(rebal.formattedCompact)")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(Color.purple)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                
                                if counts.buy > 0 || counts.sell > 0 {
                                    Text("\(counts.buy)B/\(counts.sell)S")
                                        .font(.system(size: 8, weight: .semibold))
                                        .foregroundStyle(counts.sell == 0 ? AppTheme.profit : (counts.rebal > 0 ? Color.purple : AppTheme.loss))
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: scrollCellWidth, height: categoryRowHeight)
                            .background(Color(.systemGray6))
                        }
                    }
                    
                    ForEach(row.assetRows) { assetRow in
                        HStack(spacing: 0) {
                            ForEach(months, id: \.self) { month in
                                let val = assetRow.monthlyInflows[month] ?? 0.0
                                let rebal = assetRow.monthlyRebalanced[month] ?? 0.0
                                let counts = assetRow.monthlyTradeCounts[month] ?? (0, 0, 0)
                                
                                VStack(spacing: 1) {
                                    Text(val > 0 ? val.formattedCompact : (rebal > 0 ? "-" : "-"))
                                        .font(.system(size: 10))
                                        .foregroundStyle(val > 0 ? Color.primary : Color.gray)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                    
                                    if rebal > 0 {
                                        Text("R: \(rebal.formattedCompact)")
                                            .font(.system(size: 8, weight: .bold))
                                            .foregroundStyle(Color.purple)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                    }
                                    
                                    if counts.buy > 0 || counts.sell > 0 {
                                        Text("\(counts.buy)B/\(counts.sell)S")
                                            .font(.system(size: 8, weight: .semibold))
                                            .foregroundStyle(counts.sell == 0 ? AppTheme.profit : (counts.rebal > 0 ? Color.purple : AppTheme.loss))
                                            .lineLimit(1)
                                    }
                                }
                                .frame(width: scrollCellWidth, height: assetRowHeight)
                                .background(Color(.systemBackground))
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func yearlyRightColumn(rows: [YearlyFlowRow]) -> some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Text("Year Total")
                    .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                Spacer()
            }
            .frame(width: rightColumnWidth, height: headerHeight)
            .background(Color(.systemGray5))
            
            Divider()
            
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        VStack(spacing: 1) {
                            Text(row.yearTotal.formattedCompact)
                                .font(.caption).fontWeight(.bold).foregroundStyle(AppTheme.accent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            if row.yearRebalancedTotal > 0 {
                                Text("R: \(row.yearRebalancedTotal.formattedCompact)")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(Color.purple)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            Text("\(row.yearBuyCount)B/\(row.yearSellCount)S")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(row.yearSellCount == 0 ? AppTheme.profit : Color.orange)
                                .lineLimit(1)
                        }
                        .frame(width: rightColumnWidth, height: categoryRowHeight)
                        .background(Color(.systemGray6))
                        
                        ForEach(row.assetRows) { assetRow in
                            VStack(spacing: 1) {
                                Text(assetRow.yearTotal.formattedCompact)
                                    .font(.caption).fontWeight(.semibold).foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                if assetRow.yearRebalancedTotal > 0 {
                                    Text("R: \(assetRow.yearRebalancedTotal.formattedCompact)")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(Color.purple)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                Text("\(assetRow.yearBuyCount)B/\(assetRow.yearSellCount)S")
                                    .font(.system(size: 8, weight: .semibold))
                                    .foregroundStyle(assetRow.yearSellCount == 0 ? AppTheme.profit : Color.orange)
                                    .lineLimit(1)
                            }
                            .frame(width: rightColumnWidth, height: assetRowHeight)
                            .background(Color(.systemBackground))
                        }
                    }
                }
            }
        }
    }
    
    @ViewBuilder
    private func yearlyInflowGridView(rows: [YearlyFlowRow]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Breakdown by Category & Asset (New Inflows & Rebalancing)")
                .font(.headline)
                .padding(.horizontal)
                .padding(.top, 8)
            
            HStack(spacing: 0) {
                yearlyLeftColumn(rows: rows)
                Divider()
                yearlyMiddleGrid(rows: rows)
                Divider()
                yearlyRightColumn(rows: rows)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.systemGray4), lineWidth: 1))
            .padding(.horizontal)
        }
    }

    // MARK: - Lifetime Grid Components
    @ViewBuilder
    private func lifetimeLeftColumn(rows: [LifetimeFlowRow]) -> some View {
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
            
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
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
                }
            }
        }
    }

    @ViewBuilder
    private func lifetimeMiddleGrid(rows: [LifetimeFlowRow], yearsRange: [Int]) -> some View {
        ScrollView([.horizontal, .vertical], showsIndicators: true) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(yearsRange, id: \.self) { year in
                        Text(String(year))
                            .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                            .frame(width: scrollCellWidth, height: headerHeight)
                            .background(Color(.systemGray5))
                    }
                }
                
                Divider()
                
                ForEach(rows) { row in
                    HStack(spacing: 0) {
                        ForEach(yearsRange, id: \.self) { year in
                            let val = row.yearlyNetFlows[year] ?? 0.0
                            let rebal = row.yearlyRebalanced[year] ?? 0.0
                            let counts = row.yearlyTradeCounts[year] ?? (0, 0, 0)
                            
                            VStack(spacing: 1) {
                                Text(val != 0 ? val.formattedCompact : "-")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(val == 0 ? Color.gray : (val > 0 ? AppTheme.profit : AppTheme.loss))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                
                                if rebal > 0 {
                                    Text("R: \(rebal.formattedCompact)")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(Color.purple)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                
                                if counts.buy > 0 || counts.sell > 0 {
                                    Text("\(counts.buy)B/\(counts.sell)S")
                                        .font(.system(size: 8, weight: .semibold))
                                        .foregroundStyle(counts.sell == 0 ? AppTheme.profit : (counts.rebal > 0 ? Color.purple : AppTheme.loss))
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: scrollCellWidth, height: categoryRowHeight)
                            .background(Color(.systemGray6))
                        }
                    }
                    
                    ForEach(row.assetRows) { assetRow in
                        HStack(spacing: 0) {
                            ForEach(yearsRange, id: \.self) { year in
                                let val = assetRow.yearlyNetFlows[year] ?? 0.0
                                let rebal = assetRow.yearlyRebalanced[year] ?? 0.0
                                let counts = assetRow.yearlyTradeCounts[year] ?? (0, 0, 0)
                                
                                VStack(spacing: 1) {
                                    Text(val != 0 ? val.formattedCompact : "-")
                                        .font(.system(size: 10))
                                        .foregroundStyle(val == 0 ? Color.gray : (val > 0 ? AppTheme.profit : AppTheme.loss))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                    
                                    if rebal > 0 {
                                        Text("R: \(rebal.formattedCompact)")
                                            .font(.system(size: 8, weight: .bold))
                                            .foregroundStyle(Color.purple)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                    }
                                    
                                    if counts.buy > 0 || counts.sell > 0 {
                                        Text("\(counts.buy)B/\(counts.sell)S")
                                            .font(.system(size: 8, weight: .semibold))
                                            .foregroundStyle(counts.sell == 0 ? AppTheme.profit : (counts.rebal > 0 ? Color.purple : AppTheme.loss))
                                            .lineLimit(1)
                                    }
                                }
                                .frame(width: scrollCellWidth, height: assetRowHeight)
                                .background(Color(.systemBackground))
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func lifetimeRightColumn(rows: [LifetimeFlowRow]) -> some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Text("Overall Net")
                    .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                Spacer()
            }
            .frame(width: rightColumnWidth, height: headerHeight)
            .background(Color(.systemGray5))
            
            Divider()
            
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        VStack(spacing: 1) {
                            Text(row.overallNetFlow.formattedCompact)
                                .font(.caption).fontWeight(.bold)
                                .foregroundStyle(row.overallNetFlow >= 0 ? AppTheme.profit : AppTheme.loss)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            if row.overallRebalanced > 0 {
                                Text("R: \(row.overallRebalanced.formattedCompact)")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(Color.purple)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            Text("\(row.overallBuyCount)B/\(row.overallSellCount)S")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(row.overallSellCount == 0 ? AppTheme.profit : Color.orange)
                                .lineLimit(1)
                        }
                        .frame(width: rightColumnWidth, height: categoryRowHeight)
                        .background(Color(.systemGray6))
                        
                        ForEach(row.assetRows) { assetRow in
                            VStack(spacing: 1) {
                                Text(assetRow.overallNetFlow.formattedCompact)
                                    .font(.caption).fontWeight(.semibold)
                                    .foregroundStyle(assetRow.overallNetFlow >= 0 ? AppTheme.profit : AppTheme.loss)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                if assetRow.overallRebalanced > 0 {
                                    Text("R: \(assetRow.overallRebalanced.formattedCompact)")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(Color.purple)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                Text("\(assetRow.overallBuyCount)B/\(assetRow.overallSellCount)S")
                                    .font(.system(size: 8, weight: .semibold))
                                    .foregroundStyle(assetRow.overallSellCount == 0 ? AppTheme.profit : Color.orange)
                                    .lineLimit(1)
                            }
                            .frame(width: rightColumnWidth, height: assetRowHeight)
                            .background(Color(.systemBackground))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func lifetimeInflowGridView(rows: [LifetimeFlowRow]) -> some View {
        let start = startingYear
        let end = currentYear
        let yearsRange = Array(start...end)
        
        VStack(alignment: .leading, spacing: 12) {
            Text("Lifetime Net Flows & Trade Activity (Decade View)")
                .font(.headline)
                .padding(.horizontal)
                .padding(.top, 8)
            
            HStack(spacing: 0) {
                lifetimeLeftColumn(rows: rows)
                Divider()
                lifetimeMiddleGrid(rows: rows, yearsRange: yearsRange)
                Divider()
                lifetimeRightColumn(rows: rows)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.systemGray4), lineWidth: 1))
            .padding(.horizontal)
        }
    }
}
