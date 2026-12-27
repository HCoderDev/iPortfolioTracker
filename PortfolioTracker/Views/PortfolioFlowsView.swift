//
//  PortfolioFlowsView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData
import Charts

struct PortfolioFlowsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Category.name) private var categories: [Category]
    @Query private var transactions: [AssetTransaction]
    @Query(sort: \Currency.code) private var currencies: [Currency]
    @Query(sort: \BankTransaction.transactionDate, order: .reverse) private var bankTransactions: [BankTransaction]
    @Query(sort: \ExpenseEntry.expenseDate, order: .reverse) private var expenseEntries: [ExpenseEntry]
    
    enum PeriodType: String, CaseIterable, Identifiable {
        case monthly = "Monthly"
        case yearly = "Yearly"
        case lifetime = "Lifetime"
        case custom = "Custom"
        var id: String { self.rawValue }
    }
    
    enum LifetimeChartMetric: String, CaseIterable, Identifiable {
        case newInflows = "New Inflows"
        case netFlow = "Net Flow"
        var id: String { rawValue }
    }

    @State private var selectedPeriodType: PeriodType = .monthly
    @State private var selectedYear: Int = Calendar.current.component(.year, from: Date())
    @State private var selectedMonth: Int = Calendar.current.component(.month, from: Date())
    @State private var customStartDate: Date = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    @State private var customEndDate: Date = Date()
    @State private var displayInINR: Bool = true
    @State private var lifetimeChartMetric: LifetimeChartMetric = .newInflows
    @State private var showMarkSalarySheet: Bool = false
    @State private var showSavingsBreakdownDetails: Bool = false
    
    private static let monthSymbolsList: [String] = DateFormatter().monthSymbols
    private static let shortMonthSymbolsList: [String] = DateFormatter().shortMonthSymbols

    private func transactionRate(for tx: AssetTransaction) -> Double {
        var dummy: [PersistentIdentifier: Double] = [:]
        return transactionRate(for: tx, categoryRateCache: &dummy)
    }

    private func transactionRate(for tx: AssetTransaction, categoryRateCache: inout [PersistentIdentifier: Double]) -> Double {
        guard displayInINR else { return 1.0 }
        guard let cat = tx.asset?.category else { return 1.0 }
        if cat.currencyCode == "INR" { return 1.0 }
        if let txRate = tx.inrExchangeRate { return txRate }
        let catID = cat.persistentModelID
        if let cached = categoryRateCache[catID] { return cached }
        let resolved = PortfolioMetrics.currentInrExchangeRate(for: cat, currencies: currencies)
        categoryRateCache[catID] = resolved
        return resolved
    }
    
    private var startingYear: Int {
        let calendar = Calendar.current
        var minYear: Int?
        for tx in transactions where tx.asset?.holdingType.isNonUnitized == false {
            let y = calendar.component(.year, from: tx.date)
            if let currentMin = minYear {
                if y < currentMin { minYear = y }
            } else {
                minYear = y
            }
        }
        return minYear ?? calendar.component(.year, from: Date())
    }
    
    private var currentYear: Int {
        Calendar.current.component(.year, from: Date())
    }
    
    // Set of category IDs that are expanded
    @State private var expandedCategories: Set<PersistentIdentifier> = []
    
    // Available years based on transactions, salary, and expenses
    var availableYears: [Int] {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        var uniqueYears: Set<Int> = [currentYear]
        for tx in transactions where tx.asset?.holdingType.isNonUnitized == false {
            uniqueYears.insert(calendar.component(.year, from: tx.date))
        }
        for btx in bankTransactions where btx.isSalaryCredit {
            uniqueYears.insert(calendar.component(.year, from: btx.transactionDate))
        }
        for exp in expenseEntries {
            uniqueYears.insert(calendar.component(.year, from: exp.expenseDate))
        }
        return uniqueYears.sorted(by: >)
    }
    
    var months: [Int] {
        Array(1...12)
    }
    
    func monthName(for number: Int) -> String {
        Self.monthSymbolsList[number - 1]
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
        let yearlyNewInvested: [Int: Double]
        let yearlyWithdrawn: [Int: Double]
        let yearlyNetFlows: [Int: Double]
        let yearlyRebalanced: [Int: Double]
        let yearlyTradeCounts: [Int: (buy: Int, sell: Int, rebal: Int)]
        let overallNewInvested: Double
        let overallWithdrawn: Double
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
        let yearlyNewInvested: [Int: Double]
        let yearlyWithdrawn: [Int: Double]
        let yearlyNetFlows: [Int: Double]
        let yearlyRebalanced: [Int: Double]
        let yearlyTradeCounts: [Int: (buy: Int, sell: Int, rebal: Int)]
        let overallNewInvested: Double
        let overallWithdrawn: Double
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
        Self.shortMonthSymbolsList[month - 1]
    }
    
    private var lifetimeFlowsData: [LifetimeFlowRow] {
        let calendar = Calendar.current
        var rateCache: [PersistentIdentifier: Double] = [:]

        // Single-pass grouping: category -> asset -> year stats
        var catTxByCatID: [PersistentIdentifier: [AssetTransaction]] = [:]
        var minYear: Int?
        for tx in transactions {
            guard let asset = tx.asset,
                  asset.holdingType.isNonUnitized == false,
                  let catID = asset.category?.persistentModelID else { continue }
            catTxByCatID[catID, default: []].append(tx)
            let y = calendar.component(.year, from: tx.date)
            if let currentMin = minYear {
                if y < currentMin { minYear = y }
            } else {
                minYear = y
            }
        }
        let start = minYear ?? currentYear
        let end = currentYear
        let yearsRange = start <= end ? Array(start...end) : [currentYear]

        var rows: [LifetimeFlowRow] = []
        for category in categories {
            guard let categoryTx = catTxByCatID[category.persistentModelID], !categoryTx.isEmpty else { continue }

            var categoryYearlyInvested: [Int: Double] = [:]
            var categoryYearlyRebalanced: [Int: Double] = [:]
            var categoryYearlyWithdrawn: [Int: Double] = [:]
            var categoryYearlyCounts: [Int: (buy: Int, sell: Int, rebal: Int)] = [:]
            var catOverallBuys = 0.0
            var catOverallCashedOut = 0.0
            var catOverallRebalanced = 0.0
            var catTotalBuyCount = 0
            var catTotalSellCount = 0
            var catTotalRebalCount = 0

            // Per-asset buckets built in one scan over categoryTx
            var assetsByID: [PersistentIdentifier: Asset] = [:]
            var assetYearlyBuckets: [PersistentIdentifier: [Int: (invested: Double, rebalanced: Double, withdrawn: Double, buy: Int, sell: Int, rebal: Int)]] = [:]
            var assetTotals: [PersistentIdentifier: (buys: Double, cashedOut: Double, rebalAmt: Double, buy: Int, sell: Int, rebal: Int)] = [:]

            for tx in categoryTx {
                guard let asset = tx.asset else { continue }
                let assetID = asset.persistentModelID
                assetsByID[assetID] = asset
                let year = calendar.component(.year, from: tx.date)
                let amount = tx.units * tx.pricePerUnit * transactionRate(for: tx, categoryRateCache: &rateCache)

                var bucket = assetYearlyBuckets[assetID]?[year] ?? (0, 0, 0, 0, 0, 0)
                var tot = assetTotals[assetID] ?? (0, 0, 0, 0, 0, 0)
                var catCounts = categoryYearlyCounts[year] ?? (0, 0, 0)

                if tx.type == .buy {
                    bucket.invested += amount
                    bucket.buy += 1
                    tot.buys += amount
                    tot.buy += 1
                    categoryYearlyInvested[year, default: 0.0] += amount
                    catCounts.buy += 1
                    catOverallBuys += amount
                    catTotalBuyCount += 1
                } else if tx.type == .sell {
                    bucket.sell += 1
                    tot.sell += 1
                    catCounts.sell += 1
                    catTotalSellCount += 1
                    if tx.isCapitalReinvested {
                        bucket.rebalanced += amount
                        bucket.rebal += 1
                        tot.rebalAmt += amount
                        tot.rebal += 1
                        categoryYearlyRebalanced[year, default: 0.0] += amount
                        catCounts.rebal += 1
                        catOverallRebalanced += amount
                        catTotalRebalCount += 1
                    } else {
                        bucket.withdrawn += amount
                        tot.cashedOut += amount
                        categoryYearlyWithdrawn[year, default: 0.0] += amount
                        catOverallCashedOut += amount
                    }
                }

                assetYearlyBuckets[assetID, default: [:]][year] = bucket
                assetTotals[assetID] = tot
                categoryYearlyCounts[year] = catCounts
            }

            var assetRows: [LifetimeAssetFlowRow] = []
            for asset in assetsByID.values.sorted(by: { $0.name < $1.name }) {
                let assetID = asset.persistentModelID
                let buckets = assetYearlyBuckets[assetID] ?? [:]
                let tot = assetTotals[assetID] ?? (0, 0, 0, 0, 0, 0)

                var assetYearlyNewInv: [Int: Double] = [:]
                var assetYearlyWithdrawn: [Int: Double] = [:]
                var assetYearlyNet: [Int: Double] = [:]
                var assetYearlyRebalanced: [Int: Double] = [:]
                var assetYearlyCounts: [Int: (buy: Int, sell: Int, rebal: Int)] = [:]
                for year in yearsRange {
                    let b = buckets[year] ?? (0, 0, 0, 0, 0, 0)
                    let newInv = max(0.0, b.invested - b.rebalanced)
                    assetYearlyNewInv[year] = newInv
                    assetYearlyWithdrawn[year] = b.withdrawn
                    assetYearlyNet[year] = newInv - b.withdrawn
                    assetYearlyRebalanced[year] = b.rebalanced
                    assetYearlyCounts[year] = (b.buy, b.sell, b.rebal)
                }

                let overallNewInv = max(0.0, tot.buys - tot.rebalAmt)
                let overallNet = overallNewInv - tot.cashedOut
                if overallNet != 0 || (tot.buy + tot.sell) > 0 {
                    assetRows.append(LifetimeAssetFlowRow(
                        id: "\(assetID)",
                        name: asset.name,
                        yearlyNewInvested: assetYearlyNewInv,
                        yearlyWithdrawn: assetYearlyWithdrawn,
                        yearlyNetFlows: assetYearlyNet,
                        yearlyRebalanced: assetYearlyRebalanced,
                        yearlyTradeCounts: assetYearlyCounts,
                        overallNewInvested: overallNewInv,
                        overallWithdrawn: tot.cashedOut,
                        overallNetFlow: overallNet,
                        overallRebalanced: tot.rebalAmt,
                        overallBuyCount: tot.buy,
                        overallSellCount: tot.sell,
                        overallRebalCount: tot.rebal
                    ))
                }
            }

            var categoryYearlyNewInv: [Int: Double] = [:]
            var categoryYearlyNet: [Int: Double] = [:]
            for year in yearsRange {
                let inv = categoryYearlyInvested[year] ?? 0.0
                let reb = categoryYearlyRebalanced[year] ?? 0.0
                let wdr = categoryYearlyWithdrawn[year] ?? 0.0
                let newInv = max(0.0, inv - reb)
                categoryYearlyNewInv[year] = newInv
                categoryYearlyNet[year] = newInv - wdr
                if categoryYearlyCounts[year] == nil {
                    categoryYearlyCounts[year] = (0, 0, 0)
                }
                if categoryYearlyRebalanced[year] == nil {
                    categoryYearlyRebalanced[year] = 0.0
                }
            }

            let catOverallNewInvested = max(0.0, catOverallBuys - catOverallRebalanced)
            let categoryOverallNet = catOverallNewInvested - catOverallCashedOut
            if categoryOverallNet != 0 || !assetRows.isEmpty || (catTotalBuyCount + catTotalSellCount) > 0 {
                rows.append(LifetimeFlowRow(
                    id: category.persistentModelID,
                    name: category.name,
                    currencyCode: category.currencyCode,
                    yearlyNewInvested: categoryYearlyNewInv,
                    yearlyWithdrawn: categoryYearlyWithdrawn,
                    yearlyNetFlows: categoryYearlyNet,
                    yearlyRebalanced: categoryYearlyRebalanced,
                    yearlyTradeCounts: categoryYearlyCounts,
                    overallNewInvested: catOverallNewInvested,
                    overallWithdrawn: catOverallCashedOut,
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
        var rateCache: [PersistentIdentifier: Double] = [:]

        var yearTxByCatID: [PersistentIdentifier: [AssetTransaction]] = [:]
        for tx in transactions {
            guard calendar.component(.year, from: tx.date) == selectedYear,
                  let asset = tx.asset,
                  asset.holdingType.isNonUnitized == false,
                  let catID = asset.category?.persistentModelID else { continue }
            yearTxByCatID[catID, default: []].append(tx)
        }

        var rows: [YearlyFlowRow] = []
        for category in categories {
            guard let yearTx = yearTxByCatID[category.persistentModelID], !yearTx.isEmpty else { continue }

            var categoryMonthlyBuy: [Int: Double] = [:]
            var categoryMonthlyRebalanced: [Int: Double] = [:]
            var categoryMonthlyCounts: [Int: (buy: Int, sell: Int, rebal: Int)] = [:]
            var catYearBuy = 0
            var catYearSell = 0
            var catYearRebal = 0

            var assetsByID: [PersistentIdentifier: Asset] = [:]
            var assetMonthlyBuckets: [PersistentIdentifier: [Int: (buyAmt: Double, rebalAmt: Double, buy: Int, sell: Int, rebal: Int)]] = [:]

            for tx in yearTx {
                guard let asset = tx.asset else { continue }
                let assetID = asset.persistentModelID
                assetsByID[assetID] = asset
                let month = calendar.component(.month, from: tx.date)
                let amount = tx.units * tx.pricePerUnit * transactionRate(for: tx, categoryRateCache: &rateCache)

                var bucket = assetMonthlyBuckets[assetID]?[month] ?? (0, 0, 0, 0, 0)
                var catCounts = categoryMonthlyCounts[month] ?? (0, 0, 0)

                if tx.type == .buy {
                    bucket.buyAmt += amount
                    bucket.buy += 1
                    categoryMonthlyBuy[month, default: 0.0] += amount
                    catCounts.buy += 1
                    catYearBuy += 1
                } else if tx.type == .sell {
                    bucket.sell += 1
                    catCounts.sell += 1
                    catYearSell += 1
                    if tx.isCapitalReinvested {
                        bucket.rebalAmt += amount
                        bucket.rebal += 1
                        categoryMonthlyRebalanced[month, default: 0.0] += amount
                        catCounts.rebal += 1
                        catYearRebal += 1
                    }
                }

                assetMonthlyBuckets[assetID, default: [:]][month] = bucket
                categoryMonthlyCounts[month] = catCounts
            }

            var assetRows: [YearlyAssetFlowRow] = []
            for asset in assetsByID.values.sorted(by: { $0.name < $1.name }) {
                let assetID = asset.persistentModelID
                let buckets = assetMonthlyBuckets[assetID] ?? [:]

                var assetMonthly: [Int: Double] = [:]
                var assetMonthlyRebalanced: [Int: Double] = [:]
                var assetMonthlyCounts: [Int: (buy: Int, sell: Int, rebal: Int)] = [:]
                var assetYearBuy = 0
                var assetYearSell = 0
                var assetYearRebal = 0
                var assetTotal = 0.0
                var assetRebalTotal = 0.0

                for month in 1...12 {
                    let b = buckets[month] ?? (0, 0, 0, 0, 0)
                    let newInflow = max(0.0, b.buyAmt - b.rebalAmt)
                    assetMonthly[month] = newInflow
                    assetMonthlyRebalanced[month] = b.rebalAmt
                    assetMonthlyCounts[month] = (b.buy, b.sell, b.rebal)
                    assetTotal += newInflow
                    assetRebalTotal += b.rebalAmt
                    assetYearBuy += b.buy
                    assetYearSell += b.sell
                    assetYearRebal += b.rebal
                }

                if assetTotal > 0 || assetRebalTotal > 0 || (assetYearBuy + assetYearSell) > 0 {
                    assetRows.append(YearlyAssetFlowRow(
                        id: "\(assetID)",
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

            var categoryMonthly: [Int: Double] = [:]
            var categoryTotal = 0.0
            var categoryRebalTotal = 0.0
            for month in 1...12 {
                let buyAmt = categoryMonthlyBuy[month] ?? 0.0
                let rebAmt = categoryMonthlyRebalanced[month] ?? 0.0
                let newInflow = max(0.0, buyAmt - rebAmt)
                categoryMonthly[month] = newInflow
                categoryMonthlyRebalanced[month] = rebAmt
                if categoryMonthlyCounts[month] == nil {
                    categoryMonthlyCounts[month] = (0, 0, 0)
                }
                categoryTotal += newInflow
                categoryRebalTotal += rebAmt
            }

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
        var rateCache: [PersistentIdentifier: Double] = [:]

        let calendar = Calendar.current
        let customStart = calendar.startOfDay(for: customStartDate)
        let customEnd = calendar.date(bySettingHour: 23, minute: 59, second: 59, of: customEndDate) ?? customEndDate

        var filteredTransactionsByCategory: [PersistentIdentifier: [AssetTransaction]] = [:]
        var unclassifiedCount = 0

        for tx in transactions {
            guard let asset = tx.asset,
                  asset.holdingType.isNonUnitized == false,
                  let catID = asset.category?.persistentModelID else { continue }

            let matches: Bool
            switch selectedPeriodType {
            case .lifetime:
                matches = true
            case .custom:
                matches = tx.date >= customStart && tx.date <= customEnd
            case .yearly:
                matches = calendar.component(.year, from: tx.date) == selectedYear
            case .monthly:
                let y = calendar.component(.year, from: tx.date)
                let m = calendar.component(.month, from: tx.date)
                matches = y == selectedYear && m == selectedMonth
            }
            guard matches else { continue }

            filteredTransactionsByCategory[catID, default: []].append(tx)
            if (tx.type == .sell || tx.isSellOrWithdrawal) && tx.type != .dividend && !tx.rawType.uppercased().contains("DIVIDEND") && tx.isReinvested == nil {
                unclassifiedCount += 1
            }
        }

        for category in categories {
            guard let categoryTx = filteredTransactionsByCategory[category.persistentModelID], !categoryTx.isEmpty else { continue }

            var categoryInvested = 0.0
            var categoryRebalanced = 0.0
            var categoryWithdrawn = 0.0
            var categoryBuy = 0
            var categorySell = 0
            var categoryRebal = 0
            var categoryDiv = 0

            var assetsByID: [PersistentIdentifier: Asset] = [:]
            var txByAssetID: [PersistentIdentifier: [AssetTransaction]] = [:]
            for tx in categoryTx {
                guard let asset = tx.asset else { continue }
                let assetID = asset.persistentModelID
                assetsByID[assetID] = asset
                txByAssetID[assetID, default: []].append(tx)
            }

            var assetFlows: [FlowItem] = []
            for asset in assetsByID.values.sorted(by: { $0.name < $1.name }) {
                let assetTx = txByAssetID[asset.persistentModelID] ?? []
                var assetInvested = 0.0
                var assetRebalanced = 0.0
                var assetWithdrawn = 0.0
                var assetBuy = 0
                var assetSell = 0
                var assetRebal = 0
                var assetDiv = 0

                for tx in assetTx {
                    let amount = tx.units * tx.pricePerUnit * transactionRate(for: tx, categoryRateCache: &rateCache)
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

                categoryInvested += assetInvested
                categoryRebalanced += assetRebalanced
                categoryWithdrawn += assetWithdrawn
                categoryBuy += assetBuy
                categorySell += assetSell
                categoryRebal += assetRebal
                categoryDiv += assetDiv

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
        
        let savingsLine: String = {
            switch selectedPeriodType {
            case .monthly:
                let m = BankingPortfolioIntegration.monthlySavingsMetric(
                    year: selectedYear,
                    month: selectedMonth,
                    bankTransactions: bankTransactions,
                    expenseEntries: expenseEntries
                )
                if let pct = m.savingsPercentage {
                    return "- **Salary / Expenses / Savings %**: ₹\(m.salaryIncome.formattedComma) salary, ₹\(m.expensesTotal.formattedComma) expenses -> **\(pct.formatted2)% saved**"
                }
                return "- **Salary / Expenses / Savings %**: NA (Salary: ₹\(m.salaryIncome.formattedComma), Expenses logged: \(m.expenseCount))"
            case .yearly:
                let y = BankingPortfolioIntegration.yearlySavingsMetric(
                    year: selectedYear,
                    bankTransactions: bankTransactions,
                    expenseEntries: expenseEntries
                )
                if let pct = y.savingsPercentage {
                    return "- **Yearly Savings %** (\(y.coveredMonthCount) tracked month(s)): ₹\(y.coveredSalary.formattedComma) salary, ₹\(y.coveredExpenses.formattedComma) expenses -> **\(pct.formatted2)% saved**"
                }
                return "- **Yearly Savings %**: NA (no tracked month with both salary & expenses)"
            case .lifetime:
                let l = BankingPortfolioIntegration.lifetimeSavingsSummary(
                    yearsRange: Array(startingYear...currentYear),
                    bankTransactions: bankTransactions,
                    expenseEntries: expenseEntries
                )
                if let pct = l.overallPercentage {
                    return "- **Lifetime Savings %** (\(l.coveredMonths) tracked month(s)): ₹\(l.coveredSalary.formattedComma) salary, ₹\(l.coveredExpenses.formattedComma) expenses -> **\(pct.formatted2)% saved**"
                }
                return "- **Lifetime Savings %**: NA (no tracked month with both salary & expenses)"
            case .custom:
                let c = BankingPortfolioIntegration.customRangeSavingsMetric(
                    startDate: customStartDate,
                    endDate: customEndDate,
                    bankTransactions: bankTransactions,
                    expenseEntries: expenseEntries
                )
                if let pct = c.savingsPercentage {
                    return "- **Period Savings %** (\(c.coveredMonths) tracked month(s)): ₹\(c.coveredSalary.formattedComma) salary, ₹\(c.coveredExpenses.formattedComma) expenses -> **\(pct.formatted2)% saved**"
                }
                return "- **Period Savings %**: NA"
            }
        }()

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
        \(savingsLine)
        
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


                
                // Savings Rate Card (Salary vs Expenses)
                savingsRateCard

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
                        yearlyCategoryBarChartCard(rows: yearlyRows)
                        yearlyInflowGridView(rows: yearlyRows)
                        yearlyCategoryAccordions(rows: yearlyRows)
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
                        lifetimeCategoryBarChartCard(rows: lifetimeRows)
                        lifetimeInflowGridView(rows: lifetimeRows)
                        lifetimeCategoryAccordions(rows: lifetimeRows)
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
                        monthlyInvestmentPieCard(categories: data.categories)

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
        .sheet(isPresented: $showMarkSalarySheet) {
            MarkSalaryTransactionsSheet(
                initialPeriodType: selectedPeriodType,
                initialYear: selectedYear,
                initialMonth: selectedMonth
            )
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
                        Button {
                            toggleCategory(row.id)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: expandedCategories.contains(row.id) ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(AppTheme.accent)
                                Text(row.name)
                                    .font(.caption).fontWeight(.bold).foregroundStyle(AppTheme.accent)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .frame(width: leftColumnWidth, height: categoryRowHeight)
                            .background(Color(.systemGray6))
                        }
                        .buttonStyle(.plain)
                        
                        if expandedCategories.contains(row.id) {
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
                    
                    if expandedCategories.contains(row.id) {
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
                        
                        if expandedCategories.contains(row.id) {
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
    }
    
    @ViewBuilder
    private func yearlyInflowGridView(rows: [YearlyFlowRow]) -> some View {
        let allExpanded = !rows.isEmpty && rows.allSatisfy { expandedCategories.contains($0.id) }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Monthly Matrix by Category & Asset")
                    .font(.headline)
                Spacer()
                Button(allExpanded ? "Collapse All" : "Expand All") {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        if allExpanded {
                            for r in rows { expandedCategories.remove(r.id) }
                        } else {
                            for r in rows { expandedCategories.insert(r.id) }
                        }
                    }
                }
                .font(.caption.weight(.bold))
            }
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
                        Button {
                            toggleCategory(row.id)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: expandedCategories.contains(row.id) ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(AppTheme.accent)
                                Text(row.name)
                                    .font(.caption).fontWeight(.bold).foregroundStyle(AppTheme.accent)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .frame(width: leftColumnWidth, height: categoryRowHeight)
                            .background(Color(.systemGray6))
                        }
                        .buttonStyle(.plain)
                        
                        if expandedCategories.contains(row.id) {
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
                    
                    if expandedCategories.contains(row.id) {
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
                        
                        if expandedCategories.contains(row.id) {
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
    }

    @ViewBuilder
    private func lifetimeInflowGridView(rows: [LifetimeFlowRow]) -> some View {
        let start = startingYear
        let end = currentYear
        let yearsRange = Array(start...end)
        let allExpanded = !rows.isEmpty && rows.allSatisfy { expandedCategories.contains($0.id) }
        
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Yearly Net Flows Matrix")
                    .font(.headline)
                Spacer()
                Button(allExpanded ? "Collapse All" : "Expand All") {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        if allExpanded {
                            for r in rows { expandedCategories.remove(r.id) }
                        } else {
                            for r in rows { expandedCategories.insert(r.id) }
                        }
                    }
                }
                .font(.caption.weight(.bold))
            }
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

    // MARK: - Savings Rate Card (Salary vs Expenses)

    @ViewBuilder
    private var savingsRateCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Savings Rate (Salary vs Expenses)", systemImage: "banknote.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                    Text("Calculated where both Salary credit & Expense tracking exist")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    showMarkSalarySheet = true
                } label: {
                    Label("Mark Salary", systemImage: "briefcase.fill")
                        .font(.caption2.weight(.bold))
                }
                .buttonStyle(.bordered)
                .tint(.teal)
                .controlSize(.mini)
            }

            Divider()

            switch selectedPeriodType {
            case .monthly:
                let m = BankingPortfolioIntegration.monthlySavingsMetric(
                    year: selectedYear,
                    month: selectedMonth,
                    bankTransactions: bankTransactions,
                    expenseEntries: expenseEntries
                )
                HStack(spacing: 12) {
                    savingsAmountBox(
                        title: "Salary (\(monthAbbrev(selectedMonth)))",
                        value: m.salaryIncome > 0 ? m.salaryIncome.formattedCompact(currencyCode: "INR") : "NA",
                        sub: m.salaryCount > 0 ? "\(m.salaryCount) entry" : "Not marked",
                        color: m.salaryIncome > 0 ? .teal : .secondary
                    )
                    savingsAmountBox(
                        title: "Expenses",
                        value: m.expenseCount > 0 ? m.expensesTotal.formattedCompact(currencyCode: "INR") : "NA",
                        sub: m.expenseCount > 0 ? "\(m.expenseCount) entries" : "Not tracked",
                        color: m.expenseCount > 0 ? AppTheme.warning : .secondary
                    )
                    savingsPercentageBox(pct: m.savingsPercentage)
                }
                if !m.hasValidComparisonData {
                    Text(
                        m.expenseCount == 0 && m.salaryIncome == 0
                            ? "NA — No salary marked and no expenses tracked for \(monthName(for: selectedMonth)) \(selectedYear)."
                            : (m.expenseCount == 0
                               ? "NA — Expense tracking data does not exist for \(monthName(for: selectedMonth)) \(selectedYear)."
                               : "NA — Tap \"Mark Salary\" to tag salary credit(s) for \(monthName(for: selectedMonth)) \(selectedYear).")
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                } else if let saved = m.netSavings {
                    Text("Net Saved: ₹\(saved.formattedComma) out of ₹\(m.salaryIncome.formattedComma)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(saved >= 0 ? AppTheme.profit : AppTheme.loss)
                }

            case .yearly:
                let y = BankingPortfolioIntegration.yearlySavingsMetric(
                    year: selectedYear,
                    bankTransactions: bankTransactions,
                    expenseEntries: expenseEntries
                )
                HStack(spacing: 12) {
                    savingsAmountBox(
                        title: "Tracked Salary",
                        value: y.coveredMonthCount > 0 ? y.coveredSalary.formattedCompact(currencyCode: "INR") : (y.totalSalaryInYear > 0 ? y.totalSalaryInYear.formattedCompact(currencyCode: "INR") : "NA"),
                        sub: y.coveredMonthCount > 0 ? "\(y.coveredMonthCount) comparable mo" : (y.totalSalaryInYear > 0 ? "Full yr salary" : "None"),
                        color: y.totalSalaryInYear > 0 ? .teal : .secondary
                    )
                    savingsAmountBox(
                        title: "Tracked Expenses",
                        value: y.coveredMonthCount > 0 ? y.coveredExpenses.formattedCompact(currencyCode: "INR") : "NA",
                        sub: y.coveredMonthCount > 0 ? "\(y.coveredMonthCount) comparable mo" : "No tracked months",
                        color: y.coveredMonthCount > 0 ? AppTheme.warning : .secondary
                    )
                    savingsPercentageBox(pct: y.savingsPercentage)
                }

                DisclosureGroup(
                    isExpanded: $showSavingsBreakdownDetails,
                    content: {
                        VStack(spacing: 6) {
                            ForEach(y.monthlyMetrics) { mm in
                                HStack {
                                    Text(monthAbbrev(mm.month))
                                        .font(.caption.weight(.semibold))
                                        .frame(width: 36, alignment: .leading)
                                    Text(mm.salaryIncome > 0 ? "Sal: \(mm.salaryIncome.formattedCompact(currencyCode: "INR"))" : "Sal: NA")
                                        .font(.caption2)
                                        .foregroundStyle(mm.salaryIncome > 0 ? .primary : .secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(mm.expenseCount > 0 ? "Exp: \(mm.expensesTotal.formattedCompact(currencyCode: "INR"))" : "Exp: NA")
                                        .font(.caption2)
                                        .foregroundStyle(mm.expenseCount > 0 ? AppTheme.warning : .secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    savingsPill(pct: mm.savingsPercentage)
                                }
                                .padding(.vertical, 3)
                                Divider()
                            }
                        }
                        .padding(.top, 6)
                    },
                    label: {
                        Text(
                            y.hasValidComparisonData
                                ? "Monthly Savings % (\(y.coveredMonthCount) of 12 months tracked)"
                                : "Monthly Savings % (NA — No months with both salary & expenses in \(selectedYear))"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    }
                )

            case .lifetime:
                let startYr = min(startingYear, currentYear)
                let lifetime = BankingPortfolioIntegration.lifetimeSavingsSummary(
                    yearsRange: Array(startYr...currentYear),
                    bankTransactions: bankTransactions,
                    expenseEntries: expenseEntries
                )
                HStack(spacing: 12) {
                    savingsAmountBox(
                        title: "Tracked Salary",
                        value: lifetime.coveredMonths > 0 ? lifetime.coveredSalary.formattedCompact(currencyCode: "INR") : "NA",
                        sub: lifetime.coveredMonths > 0 ? "\(lifetime.coveredMonths) tracked mo" : "No overlap",
                        color: lifetime.coveredMonths > 0 ? .teal : .secondary
                    )
                    savingsAmountBox(
                        title: "Tracked Expenses",
                        value: lifetime.coveredMonths > 0 ? lifetime.coveredExpenses.formattedCompact(currencyCode: "INR") : "NA",
                        sub: lifetime.coveredMonths > 0 ? "From tracked mo" : "Not tracked",
                        color: lifetime.coveredMonths > 0 ? AppTheme.warning : .secondary
                    )
                    savingsPercentageBox(pct: lifetime.overallPercentage)
                }

                DisclosureGroup(
                    isExpanded: $showSavingsBreakdownDetails,
                    content: {
                        VStack(spacing: 6) {
                            ForEach(lifetime.yearly.sorted(by: { $0.year > $1.year })) { ym in
                                HStack {
                                    Text(String(ym.year))
                                        .font(.caption.weight(.bold))
                                        .frame(width: 44, alignment: .leading)
                                    Text(ym.coveredMonthCount > 0 ? "Sal: \(ym.coveredSalary.formattedCompact(currencyCode: "INR"))" : (ym.totalSalaryInYear > 0 ? "Sal: \(ym.totalSalaryInYear.formattedCompact(currencyCode: "INR"))" : "Sal: NA"))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(ym.coveredMonthCount > 0 ? "Exp: \(ym.coveredExpenses.formattedCompact(currencyCode: "INR"))" : "Exp: NA")
                                        .font(.caption2)
                                        .foregroundStyle(ym.coveredMonthCount > 0 ? AppTheme.warning : .secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    savingsPill(pct: ym.savingsPercentage)
                                }
                                .padding(.vertical, 3)
                                Divider()
                            }
                        }
                        .padding(.top, 6)
                    },
                    label: {
                        Text(
                            lifetime.coveredMonths > 0
                                ? "Yearly Savings % (\(lifetime.coveredMonths) tracked month(s))"
                                : "Yearly Savings % (NA — No tracked months yet)"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    }
                )

            case .custom:
                let c = BankingPortfolioIntegration.customRangeSavingsMetric(
                    startDate: customStartDate,
                    endDate: customEndDate,
                    bankTransactions: bankTransactions,
                    expenseEntries: expenseEntries
                )
                HStack(spacing: 12) {
                    savingsAmountBox(
                        title: "Salary",
                        value: c.coveredMonths > 0 ? c.coveredSalary.formattedCompact(currencyCode: "INR") : (c.rawSalary > 0 ? c.rawSalary.formattedCompact(currencyCode: "INR") : "NA"),
                        sub: c.coveredMonths > 0 ? "\(c.coveredMonths) tracked mo" : (c.rawSalary > 0 ? "Period salary" : "Not marked"),
                        color: c.rawSalary > 0 ? .teal : .secondary
                    )
                    savingsAmountBox(
                        title: "Expenses",
                        value: c.coveredMonths > 0 ? c.coveredExpenses.formattedCompact(currencyCode: "INR") : (c.expenseCount > 0 ? c.rawExpenses.formattedCompact(currencyCode: "INR") : "NA"),
                        sub: c.expenseCount > 0 ? "\(c.expenseCount) entries" : "Not tracked",
                        color: c.expenseCount > 0 ? AppTheme.warning : .secondary
                    )
                    savingsPercentageBox(pct: c.savingsPercentage)
                }
            }
        }
        .modifier(AppTheme.cardStyle())
        .padding(.horizontal, 20)
    }

    private func savingsAmountBox(title: String, value: String, sub: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(sub)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func savingsPercentageBox(pct: Double?) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("Saving %")
                .font(.caption2)
                .foregroundStyle(.secondary)
            if let pct {
                Text("\(pct.formatted2)%")
                    .font(.headline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(pct >= 30 ? AppTheme.profit : (pct >= 0 ? AppTheme.warning : AppTheme.loss))
                Text(pct >= 0 ? "of salary" : "overspent")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            } else {
                Text("NA")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.secondary)
                Text("Need both")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 74, alignment: .trailing)
        .padding(8)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func savingsPill(pct: Double?) -> some View {
        Group {
            if let pct {
                Text("\(pct.formatted2)%")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background((pct >= 30 ? AppTheme.profit : (pct >= 0 ? AppTheme.warning : AppTheme.loss)).opacity(0.15))
                    .foregroundStyle(pct >= 30 ? AppTheme.profit : (pct >= 0 ? AppTheme.warning : AppTheme.loss))
                    .clipShape(Capsule())
            } else {
                Text("NA")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.14))
                    .foregroundStyle(.secondary)
                    .clipShape(Capsule())
            }
        }
    }

    // MARK: - Monthly / Custom Investment Allocation Pie Chart

    @ViewBuilder
    private func monthlyInvestmentPieCard(categories: [CategoryFlow]) -> some View {
        let usesFreshInflows = categories.contains { $0.newInvested > 0 }
        let slices: [PieSlice] = categories.compactMap { cf in
            let v = usesFreshInflows ? cf.newInvested : cf.invested
            return v > 0 ? PieSlice(label: cf.category.name, value: v) : nil
        }
        if !slices.isEmpty {
            let periodDesc = selectedPeriodType == .monthly
                ? "\(monthName(for: selectedMonth)) \(selectedYear)"
                : "Selected Custom Period"
            AllocationChartOrTableCard(
                title: "Where Investments Went",
                subtitle: "\(usesFreshInflows ? "New Capital Inflows" : "Gross Buys (Rebalanced)") · \(periodDesc)",
                slices: slices,
                currencyCode: displayInINR ? "INR" : (categories.first?.category.currencyCode ?? "INR"),
                hintText: "Tap a category to expand its asset breakdown below",
                onSelectSlice: { slice in
                    if let match = categories.first(where: { $0.category.name == slice.label }) {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            _ = expandedCategories.insert(match.id)
                        }
                    }
                }
            )
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Yearly & Lifetime Category Bar Charts

    private struct CategoryBarDatum: Identifiable {
        let id: String
        let periodLabel: String
        let categoryName: String
        let value: Double
    }

    @ViewBuilder
    private func yearlyCategoryBarChartCard(rows: [YearlyFlowRow]) -> some View {
        let catNames = rows.map(\.name)
        let points: [CategoryBarDatum] = months.flatMap { m -> [CategoryBarDatum] in
            let label = monthAbbrev(m)
            return rows.compactMap { row -> CategoryBarDatum? in
                let val = row.monthlyInflows[m] ?? 0.0
                guard val > 0 else { return nil }
                return CategoryBarDatum(
                    id: "\(m)|\(row.name)",
                    periodLabel: label,
                    categoryName: row.name,
                    value: val
                )
            }
        }
        let currencyCode = displayInINR ? "INR" : (rows.first?.currencyCode ?? "INR")
        let colorRange = catNames.enumerated().map { AppTheme.chartColors[$0.offset % AppTheme.chartColors.count] }

        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Monthly Investments by Category (\(String(selectedYear)))")
                    .font(.headline)
                Text("New fresh inflows stacked across asset categories")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if points.isEmpty {
                Text("No fresh buy inflows recorded in \(String(selectedYear)).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                Chart(points) { pt in
                    BarMark(
                        x: .value("Month", pt.periodLabel),
                        y: .value("Inflow", pt.value)
                    )
                    .foregroundStyle(by: .value("Category", pt.categoryName))
                }
                .chartForegroundStyleScale(domain: catNames, range: colorRange)
                .chartXAxis {
                    AxisMarks(values: months.map { monthAbbrev($0) }) { val in
                        AxisValueLabel {
                            if let s = val.as(String.self) {
                                Text(s).font(.system(size: 10))
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks { val in
                        AxisGridLine()
                        if let d = val.as(Double.self) {
                            AxisValueLabel {
                                Text(d.formattedCompactChart(currencyCode: currencyCode))
                                    .font(.caption2)
                            }
                        }
                    }
                }
                .frame(height: 220)
            }
        }
        .modifier(AppTheme.cardStyle())
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private func lifetimeCategoryBarChartCard(rows: [LifetimeFlowRow]) -> some View {
        let start = startingYear
        let end = currentYear
        let yearsRange = start <= end ? Array(start...end) : [currentYear]
        let catNames = rows.map(\.name)
        let points: [CategoryBarDatum] = yearsRange.flatMap { yr -> [CategoryBarDatum] in
            let label = String(yr)
            return rows.compactMap { row -> CategoryBarDatum? in
                let val: Double = lifetimeChartMetric == .newInflows
                    ? (row.yearlyNewInvested[yr] ?? 0.0)
                    : (row.yearlyNetFlows[yr] ?? 0.0)
                guard abs(val) > 0.0001 else { return nil }
                return CategoryBarDatum(
                    id: "\(yr)|\(row.name)",
                    periodLabel: label,
                    categoryName: row.name,
                    value: val
                )
            }
        }
        let currencyCode = displayInINR ? "INR" : (rows.first?.currencyCode ?? "INR")
        let colorRange = catNames.enumerated().map { AppTheme.chartColors[$0.offset % AppTheme.chartColors.count] }

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Yearly Investments by Category")
                        .font(.headline)
                    Text("\(start) – \(end) across asset categories")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Metric", selection: $lifetimeChartMetric) {
                    ForEach(LifetimeChartMetric.allCases) { metric in
                        Text(metric.rawValue).tag(metric)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
            }

            if points.isEmpty {
                Text("No inflows matching the selected metric across \(start)–\(end).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                Chart(points) { pt in
                    BarMark(
                        x: .value("Year", pt.periodLabel),
                        y: .value("Amount", pt.value)
                    )
                    .foregroundStyle(by: .value("Category", pt.categoryName))
                }
                .chartForegroundStyleScale(domain: catNames, range: colorRange)
                .chartYAxis {
                    AxisMarks { val in
                        AxisGridLine()
                        if let d = val.as(Double.self) {
                            AxisValueLabel {
                                Text(d.formattedCompactChart(currencyCode: currencyCode))
                                    .font(.caption2)
                            }
                        }
                    }
                }
                .frame(height: 220)
            }
        }
        .modifier(AppTheme.cardStyle())
        .padding(.horizontal, 20)
    }

    // MARK: - Yearly & Lifetime Category Accordions (Matching Monthly View)

    @ViewBuilder
    private func yearlyCategoryAccordions(rows: [YearlyFlowRow]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Breakdown by Category & Asset (\(String(selectedYear)))")
                .font(.headline)
                .padding(.horizontal)
                .padding(.top, 8)

            ForEach(rows) { row in
                let code = displayInINR ? "INR" : row.currencyCode
                VStack(spacing: 0) {
                    Button {
                        toggleCategory(row.id)
                    } label: {
                        VStack(spacing: 8) {
                            HStack {
                                Text(row.name)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("(\(displayInINR ? "INR ₹" : row.currencyCode))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                HStack(spacing: 4) {
                                    Text("\(row.yearBuyCount)B / \(row.yearSellCount)S")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(row.yearSellCount == 0 ? AppTheme.profit.opacity(0.12) : Color.orange.opacity(0.12))
                                        .foregroundStyle(row.yearSellCount == 0 ? AppTheme.profit : Color.orange)
                                        .clipShape(Capsule())

                                    if row.yearRebalancedTotal > 0 {
                                        Text("Rebal")
                                            .font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(Color.purple.opacity(0.15))
                                            .foregroundStyle(Color.purple)
                                            .clipShape(Capsule())
                                    }
                                }
                                Image(systemName: expandedCategories.contains(row.id) ? "chevron.up" : "chevron.down")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("New Inflows")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text(row.yearTotal.formattedCompact(currencyCode: code))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.accent)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                    Text("\(row.yearBuyCount) Buy Txs")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(AppTheme.profit)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                VStack(alignment: .center, spacing: 2) {
                                    Text("Rebalanced")
                                        .font(.caption2)
                                        .foregroundStyle(row.yearRebalancedTotal > 0 ? Color.purple : .secondary)
                                    Text(row.yearRebalancedTotal > 0 ? row.yearRebalancedTotal.formattedCompact(currencyCode: code) : "-")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(row.yearRebalancedTotal > 0 ? Color.purple : .secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                    Text("\(row.yearRebalCount) Rebal Sells")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(row.yearRebalCount > 0 ? Color.purple : .secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .center)

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("Assets Active")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text("\(row.assetRows.count)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("\(row.yearSellCount - row.yearRebalCount) Cash Sells")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle((row.yearSellCount - row.yearRebalCount) == 0 ? .secondary : AppTheme.loss)
                                }
                                .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                        .padding(16)
                        .background(Color(.systemGray6))
                    }
                    .buttonStyle(.plain)

                    if expandedCategories.contains(row.id) {
                        VStack(spacing: 0) {
                            Divider()
                            HStack {
                                Text("Asset Name")
                                    .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("New Inflows")
                                    .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                Text("Rebalanced")
                                    .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                Text("Trades")
                                    .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                                    .frame(width: 64, alignment: .trailing)
                            }
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(Color(.systemGray6).opacity(0.5))

                            ForEach(row.assetRows) { assetRow in
                                Divider()
                                HStack {
                                    Text(assetRow.name)
                                        .font(.footnote.weight(.semibold))
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(assetRow.yearTotal > 0 ? assetRow.yearTotal.formattedCompact(currencyCode: code) : "-")
                                        .font(.caption)
                                        .foregroundStyle(assetRow.yearTotal > 0 ? AppTheme.accent : .secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                    Text(assetRow.yearRebalancedTotal > 0 ? assetRow.yearRebalancedTotal.formattedCompact(currencyCode: code) : "-")
                                        .font(.caption)
                                        .foregroundStyle(assetRow.yearRebalancedTotal > 0 ? Color.purple : .secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                    Text("\(assetRow.yearBuyCount)B/\(assetRow.yearSellCount)S")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(assetRow.yearSellCount == 0 ? AppTheme.profit : Color.orange)
                                        .frame(width: 64, alignment: .trailing)
                                }
                                .padding(.horizontal, 16).padding(.vertical, 10)
                            }
                        }
                        .background(Color(.systemGray6).opacity(0.3))
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.systemGray5), lineWidth: 1))
                .padding(.horizontal)
            }
        }
    }

    @ViewBuilder
    private func lifetimeCategoryAccordions(rows: [LifetimeFlowRow]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Breakdown by Category & Asset (Lifetime)")
                .font(.headline)
                .padding(.horizontal)
                .padding(.top, 8)

            ForEach(rows) { row in
                let code = displayInINR ? "INR" : row.currencyCode
                VStack(spacing: 0) {
                    Button {
                        toggleCategory(row.id)
                    } label: {
                        VStack(spacing: 8) {
                            HStack {
                                Text(row.name)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("(\(displayInINR ? "INR ₹" : row.currencyCode))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                HStack(spacing: 4) {
                                    Text("\(row.overallBuyCount)B / \(row.overallSellCount)S")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(row.overallSellCount == 0 ? AppTheme.profit.opacity(0.12) : Color.orange.opacity(0.12))
                                        .foregroundStyle(row.overallSellCount == 0 ? AppTheme.profit : Color.orange)
                                        .clipShape(Capsule())

                                    if row.overallRebalanced > 0 {
                                        Text("Rebal")
                                            .font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(Color.purple.opacity(0.15))
                                            .foregroundStyle(Color.purple)
                                            .clipShape(Capsule())
                                    }
                                }
                                Image(systemName: expandedCategories.contains(row.id) ? "chevron.up" : "chevron.down")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("New Inflows")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text(row.overallNewInvested.formattedCompact(currencyCode: code))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.accent)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                    Text("\(row.overallBuyCount) Buy Txs")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(AppTheme.profit)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                VStack(alignment: .center, spacing: 2) {
                                    Text("Withdrawn")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text(row.overallWithdrawn > 0 ? row.overallWithdrawn.formattedCompact(currencyCode: code) : "-")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(row.overallWithdrawn > 0 ? AppTheme.loss : .secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                    Text("\(row.overallSellCount - row.overallRebalCount) Cash Sells")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle((row.overallSellCount - row.overallRebalCount) == 0 ? .secondary : AppTheme.loss)
                                }
                                .frame(maxWidth: .infinity, alignment: .center)

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("Net Flow")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text(row.overallNetFlow.formattedCompact(currencyCode: code))
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(row.overallNetFlow >= 0 ? AppTheme.profit : AppTheme.loss)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                    Text("\(row.assetRows.count) Assets")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                        .padding(16)
                        .background(Color(.systemGray6))
                    }
                    .buttonStyle(.plain)

                    if expandedCategories.contains(row.id) {
                        VStack(spacing: 0) {
                            Divider()
                            HStack {
                                Text("Asset Name")
                                    .font(.caption2).fontWeight(.bold).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("New Inflow")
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

                            ForEach(row.assetRows) { assetRow in
                                Divider()
                                HStack {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(assetRow.name)
                                            .font(.footnote.weight(.semibold))
                                            .lineLimit(1)
                                        Text("\(assetRow.overallBuyCount)B / \(assetRow.overallSellCount)S")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(assetRow.overallSellCount == 0 ? AppTheme.profit : Color.orange)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                    Text(assetRow.overallNewInvested > 0 ? assetRow.overallNewInvested.formattedCompact(currencyCode: code) : "-")
                                        .font(.caption)
                                        .foregroundStyle(assetRow.overallNewInvested > 0 ? AppTheme.accent : .secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .frame(maxWidth: .infinity, alignment: .trailing)

                                    Text(assetRow.overallWithdrawn > 0 ? assetRow.overallWithdrawn.formattedCompact(currencyCode: code) : "-")
                                        .font(.caption)
                                        .foregroundStyle(assetRow.overallWithdrawn > 0 ? AppTheme.loss : .secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .frame(maxWidth: .infinity, alignment: .trailing)

                                    Text(assetRow.overallNetFlow.formattedCompact(currencyCode: code))
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(assetRow.overallNetFlow == 0 ? .secondary : (assetRow.overallNetFlow > 0 ? AppTheme.profit : AppTheme.loss))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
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
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.systemGray5), lineWidth: 1))
                .padding(.horizontal)
            }
        }
    }
}

// MARK: - Mark Bank Credit Transactions as Salary Sheet

struct MarkSalaryTransactionsSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \BankTransaction.transactionDate, order: .reverse) private var allBankTransactions: [BankTransaction]

    let initialPeriodType: PortfolioFlowsView.PeriodType
    let initialYear: Int
    let initialMonth: Int

    @State private var scopeFilter: SalaryPickerScope
    @State private var searchText = ""

    enum SalaryPickerScope: String, CaseIterable, Identifiable {
        case currentPeriod = "Selected Period"
        case allCredits = "All Bank Credits"
        var id: String { rawValue }
    }

    init(initialPeriodType: PortfolioFlowsView.PeriodType, initialYear: Int, initialMonth: Int) {
        self.initialPeriodType = initialPeriodType
        self.initialYear = initialYear
        self.initialMonth = initialMonth
        _scopeFilter = State(initialValue: (initialPeriodType == .monthly || initialPeriodType == .yearly) ? .currentPeriod : .allCredits)
    }

    private var eligibleCreditTransactions: [BankTransaction] {
        let cal = Calendar.current
        return allBankTransactions.filter { tx in
            guard tx.canToggleSalaryStatus || tx.isSalaryCredit else { return false }
            if scopeFilter == .currentPeriod {
                let y = cal.component(.year, from: tx.transactionDate)
                let m = cal.component(.month, from: tx.transactionDate)
                if initialPeriodType == .monthly {
                    guard y == initialYear && m == initialMonth else { return false }
                } else if initialPeriodType == .yearly {
                    guard y == initialYear else { return false }
                }
            }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                let matchDesc = tx.txDescription.lowercased().contains(q)
                let matchAcc = tx.account?.displayTitle.lowercased().contains(q) ?? false
                let matchNotes = tx.notes?.lowercased().contains(q) ?? false
                if !matchDesc && !matchAcc && !matchNotes { return false }
            }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Scope", selection: $scopeFilter) {
                        ForEach(SalaryPickerScope.allCases) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)

                    TextField("Search description, bank account...", text: $searchText)
                        .textFieldStyle(.plain)
                } footer: {
                    Text("Toggle Salary on any credited deposit to include it in Monthly & Yearly Savings % calculations.")
                }

                if eligibleCreditTransactions.isEmpty {
                    ContentUnavailableView(
                        "No Eligible Credit Transactions",
                        systemImage: "briefcase",
                        description: Text("Switch to \"All Bank Credits\" or record a credit deposit in your bank account first.")
                    )
                } else {
                    Section("Credit Entries (\(eligibleCreditTransactions.count))") {
                        ForEach(eligibleCreditTransactions) { tx in
                            Toggle(isOn: Binding(
                                get: { tx.isSalaryCredit },
                                set: { markAsSalary in
                                    let newType: BankTransactionType = markAsSalary ? .salaryCredit : .deposit
                                    tx.transactionType = newType
                                    tx.account?.updatedAt = Date()
                                    let stamp = Date().formatted(date: .abbreviated, time: .shortened)
                                    tx.auditLog = ((tx.auditLog ?? "") + "\nMarked \(newType.rawValue) on \(stamp)")
                                        .trimmingCharacters(in: .whitespacesAndNewlines)
                                    try? modelContext.save()
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(tx.txDescription)
                                            .font(.subheadline.weight(.medium))
                                        Spacer()
                                        Text(tx.amount.formattedINR())
                                            .font(.subheadline.weight(.bold))
                                            .monospacedDigit()
                                            .foregroundStyle(.teal)
                                    }
                                    Text("\(tx.transactionDate.formatted(date: .abbreviated, time: .omitted)) · \(tx.account?.displayTitle ?? "Bank") · \(tx.transactionType.rawValue)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tint(.teal)
                        }
                    }
                }
            }
            .navigationTitle("Mark Salary Transactions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .bold()
                }
            }
        }
    }
}
