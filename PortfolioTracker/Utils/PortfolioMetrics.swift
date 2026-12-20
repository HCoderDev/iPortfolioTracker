//
//  PortfolioMetrics.swift
//  PortfolioTracker
//

import Foundation
import SwiftData
import SwiftUI

enum XirrMode: String, CaseIterable, Identifiable {
    case lifetime = "Lifetime XIRR"
    case active = "Active XIRR"
    
    var id: String { rawValue }
    
    var title: String {
        switch self {
        case .lifetime: return "Lifetime XIRR"
        case .active: return "Active XIRR"
        }
    }
    
    var shortTitle: String {
        switch self {
        case .lifetime: return "Lifetime"
        case .active: return "Active"
        }
    }
}

enum PortfolioMetrics {
    static func defaultCurrency(in currencies: [Currency]) -> Currency? {
        currencies.first(where: \.isDefault) ?? currencies.first
    }
    
    static func normalizeDefaultCurrencies(_ currencies: [Currency]) {
        guard !currencies.isEmpty else { return }
        
        if let defaultCurrency = currencies.first(where: \.isDefault) {
            for currency in currencies where currency.persistentModelID != defaultCurrency.persistentModelID {
                currency.isDefault = false
            }
        } else {
            currencies[0].isDefault = true
            for currency in currencies.dropFirst() {
                currency.isDefault = false
            }
        }
    }
    
    static func orderedTransactions(_ transactions: [AssetTransaction]) -> [AssetTransaction] {
        transactions.sorted {
            if $0.date == $1.date {
                return $0.createdAt < $1.createdAt
            }
            return $0.date < $1.date
        }
    }
    
    static func reverseOrderedTransactions(_ transactions: [AssetTransaction]) -> [AssetTransaction] {
        Array(orderedTransactions(transactions).reversed())
    }
    
    static func totalUnits(for transactions: [AssetTransaction]) -> Double {
        let total = transactions.reduce(0.0) { partialResult, transaction in
            if transaction.type == .dividend || transaction.rawType.uppercased().contains("DIVIDEND") || !transaction.config.isUnitBased {
                return partialResult
            }
            switch transaction.type {
            case .buy: return partialResult + transaction.units
            case .sell: return partialResult - transaction.units
            case .dividend: return partialResult
            }
        }
        return abs(total) < 0.000001 ? 0.0 : total
    }
    
    static func totalUnits(for asset: Asset, asOf date: Date? = nil) -> Double {
        if isSoldOff(asset, asOf: date) {
            return 0.0
        }
        if asset.holdingType.isNonUnitized {
            return 1.0
        }
        let txs = date != nil ? asset.transactions.filter { $0.date <= date! } : asset.transactions
        return totalUnits(for: txs)
    }

    static func isSoldOff(_ asset: Asset, asOf date: Date? = nil) -> Bool {
        if asset.isCompleted {
            return true
        }
        let txs = date != nil ? asset.transactions.filter { $0.date <= date! } : asset.transactions
        if asset.holdingType.isNonUnitized {
            if txs.contains(where: { 
                $0.config.closesAsset || 
                $0.type == .sell || 
                $0.rawType.uppercased() == "SELL" || 
                $0.rawType.uppercased() == "MATURITY" || 
                $0.rawType.uppercased() == "SURRENDER" || 
                $0.rawType.uppercased() == "CLOSURE" 
            }) {
                return true
            }
            if asset.holdingType.isCashPosition {
                return false
            }
            let hasOutflow = txs.contains { $0.config.cashDirection == .outflow || $0.type == .buy }
            let hasInflow = txs.contains { $0.config.cashDirection == .inflow || $0.type == .sell }
            if hasOutflow && hasInflow {
                let txBalance = txs.reduce(0.0) { sum, tx in
                    let cfg = tx.config
                    guard cfg.affectsAssetValue else { return sum }
                    if cfg.cashDirection == .outflow || cfg.cashDirection == .internalAccrual {
                        return sum + tx.amount
                    } else if cfg.cashDirection == .inflow {
                        return sum - tx.amount
                    }
                    return sum
                }
                if txBalance <= 0.0001 {
                    return true
                }
            }
            return false
        }
        let remainingUnits = totalUnits(for: txs)
        return abs(remainingUnits) <= 0.000001 && txs.contains(where: { $0.type == .buy })
    }
    
    static func totalInterestAccrued(for asset: Asset, asOf date: Date? = nil) -> Double {
        let txs = date != nil ? asset.transactions.filter { $0.date <= date! } : asset.transactions
        return txs.filter { $0.config.affectsProfit }.reduce(0.0) { $0 + $1.amount }
    }
    
    static func investedValue(for asset: Asset, asOf date: Date? = nil) -> Double {
        if isSoldOff(asset, asOf: date) {
            return 0.0
        }
        let txs = date != nil ? asset.transactions.filter { $0.date <= date! } : asset.transactions
        if asset.holdingType.isNonUnitized {
            let investedAffectingTxs = txs.filter { $0.config.affectsInvestedAmount }
            if !investedAffectingTxs.isEmpty {
                let txInvested = investedAffectingTxs.reduce(0.0) { sum, tx in
                    let cfg = tx.config
                    if cfg.cashDirection == .outflow {
                        return sum + tx.amount
                    } else if cfg.cashDirection == .inflow {
                        return sum - tx.amount
                    }
                    return sum
                }
                if txInvested > 0 {
                    return txInvested
                } else {
                    return 0.0
                }
            }
            if asset.principalAmount > 0 {
                return asset.principalAmount
            }
            if asset.premiumAmount > 0 {
                return asset.premiumAmount
            }
            let totalProfit = totalInterestAccrued(for: asset, asOf: date)
            return max(0, asset.currentPrice - totalProfit)
        }
        return FifoCalculator.calculate(transactions: txs).holdings.reduce(0.0) { partialResult, lot in
            partialResult + (lot.remainingUnits * lot.buyPrice)
        }
    }
    
    static func lifetimeInvested(for asset: Asset) -> Double {
        if asset.holdingType.isNonUnitized {
            let sumOutflows = asset.transactions.filter { $0.config.affectsInvestedAmount && $0.config.cashDirection == .outflow }.reduce(0.0) { $0 + $1.amount }
            if sumOutflows > 0 { return sumOutflows }
            if asset.principalAmount > 0 { return asset.principalAmount }
            if asset.premiumAmount > 0 { return asset.premiumAmount }
            return investedValue(for: asset)
        }
        return FifoCalculator.calculate(transactions: asset.transactions).lifetimeInvested
    }
    
    static func lifetimeRetrieved(for asset: Asset) -> Double {
        if asset.holdingType.isNonUnitized {
            return asset.transactions.filter { $0.config.cashDirection == .inflow }.reduce(0.0) { $0 + $1.amount }
        }
        return FifoCalculator.calculate(transactions: asset.transactions).lifetimeRetrieved
    }
    
    static func currentValue(for asset: Asset, asOf date: Date? = nil) -> Double {
        if isSoldOff(asset, asOf: date) {
            return 0.0
        }
        let txs = date != nil ? asset.transactions.filter { $0.date <= date! } : asset.transactions
        if asset.holdingType.isNonUnitized {
            let valueAffectingTxs = txs.filter { $0.config.affectsAssetValue }
            if !valueAffectingTxs.isEmpty {
                let txBalance = valueAffectingTxs.reduce(0.0) { sum, tx in
                    let cfg = tx.config
                    if cfg.cashDirection == .outflow || cfg.cashDirection == .internalAccrual {
                        return sum + tx.amount
                    } else if cfg.cashDirection == .inflow {
                        return sum - tx.amount
                    }
                    return sum
                }
                if txBalance > 0 {
                    return asset.holdingType.isCashPosition ? txBalance : max(txBalance, asset.currentPrice)
                } else {
                    return 0.0
                }
            }
            if asset.currentPrice > 0 {
                return asset.currentPrice
            }
            if asset.principalAmount > 0 {
                return asset.principalAmount
            }
            if asset.premiumAmount > 0 {
                return asset.premiumAmount
            }
            return 0.0
        }
        return totalUnits(for: txs) * asset.currentPrice
    }
    
    static func unrealizedGainLoss(for asset: Asset) -> Double {
        currentValue(for: asset) - investedValue(for: asset)
    }
    
    static func lifetimeDividend(for asset: Asset) -> Double {
        asset.transactions.filter { $0.type == .dividend || $0.rawType.uppercased().contains("DIVIDEND") }.reduce(0.0) { $0 + $1.amount }
    }
    
    static func cashFlows(for asset: Asset, mode: XirrMode = .lifetime, valuationDate: Date = Date()) -> [CashFlow] {
        if mode == .active {
            return activeCashFlows(for: asset, valuationDate: valuationDate)
        } else {
            return lifetimeCashFlows(for: asset, valuationDate: valuationDate)
        }
    }
    
    private static func lifetimeCashFlows(for asset: Asset, valuationDate: Date = Date()) -> [CashFlow] {
        let transactions = orderedTransactions(asset.transactions)
        var cashFlows: [CashFlow] = []
        
        for tx in transactions {
            let cfg = tx.config
            let amount = tx.amount
            let uRaw = tx.rawType.uppercased()
            if cfg.cashDirection == .outflow {
                cashFlows.append(CashFlow(amount: -amount, date: tx.date))
            } else if cfg.cashDirection == .inflow || cfg.cashDirection == .internalAccrual || tx.type == .dividend || uRaw.contains("DIVIDEND") || uRaw.contains("INTEREST") || uRaw.contains("COUPON") {
                cashFlows.append(CashFlow(amount: amount, date: tx.date))
            }
        }
        
        let currVal = currentValue(for: asset)
        if currVal > 0 && !isSoldOff(asset) {
            cashFlows.append(CashFlow(amount: currVal, date: valuationDate))
        }
        
        return cashFlows
    }
    
    private static func activeCashFlows(for asset: Asset, valuationDate: Date = Date()) -> [CashFlow] {
        let hasSellTx = asset.transactions.contains { $0.type == .sell || $0.rawType.uppercased().contains("SELL") }
        if asset.holdingType.isNonUnitized || !hasSellTx {
            return lifetimeCashFlows(for: asset, valuationDate: valuationDate)
        }
        
        let fifoResult = FifoCalculator.calculate(transactions: asset.transactions)
        let holdings = fifoResult.holdings
        guard !holdings.isEmpty else { return [] }
        
        var cashFlows: [CashFlow] = []
        
        for lot in holdings {
            let cost = lot.remainingUnits * lot.buyPrice
            cashFlows.append(CashFlow(amount: -cost, date: lot.date))
        }
        
        if let oldestActiveDate = holdings.map({ $0.date }).min() {
            let divTxs = asset.transactions.filter {
                ($0.type == .dividend || $0.rawType.uppercased().contains("DIVIDEND") || $0.rawType.uppercased().contains("INTEREST") || $0.rawType.uppercased().contains("COUPON")) && $0.date >= oldestActiveDate
            }
            for tx in divTxs {
                cashFlows.append(CashFlow(amount: tx.amount, date: tx.date))
            }
        }
        
        let currVal = currentValue(for: asset)
        if currVal > 0 && !isSoldOff(asset) {
            cashFlows.append(CashFlow(amount: currVal, date: valuationDate))
        }
        
        return cashFlows
    }
    
    static func xirr(for asset: Asset, mode: XirrMode = .lifetime, valuationDate: Date = Date()) -> Double? {
        XirrCalculator.calculateXirr(cashFlows: cashFlows(for: asset, mode: mode, valuationDate: valuationDate))
    }
    
    static func holdingDurationText(for asset: Asset, asOf date: Date = Date()) -> String {
        let txs = asset.transactions.filter { $0.config.cashDirection == .outflow }
        guard let firstTx = txs.min(by: { $0.date < $1.date }), currentValue(for: asset) > 0 else {
            return "N/A"
        }
        
        let days = Calendar.current.dateComponents([.day], from: firstTx.date, to: date).day ?? 0
        
        if days >= 365 {
            return "\(days / 365) yr, \(days % 365) d"
        }
        
        if days >= 30 {
            return "\(days / 30) mo, \(days % 30) d"
        }
        
        return "\(days) d"
    }
    
    static func normalizedValue(
        _ value: Double,
        currencyCode: String,
        defaultCurrency: Currency?,
        currencies: [Currency]
    ) -> Double {
        guard
            let defaultCurrency,
            defaultCurrency.exchangeRate != 0,
            let sourceCurrency = currencies.first(where: { $0.code == currencyCode }),
            sourceCurrency.exchangeRate != 0
        else {
            return value
        }
        
        return (value * sourceCurrency.exchangeRate) / defaultCurrency.exchangeRate
    }
    
    static func currentInrExchangeRate(for category: Category, currencies: [Currency]) -> Double {
        if category.currencyCode == "INR" {
            return 1.0
        }
        if let lastRate = category.lastInrExchangeRate {
            return lastRate
        }
        guard
            let inrCurrency = currencies.first(where: { $0.code == "INR" }),
            let catCurrency = currencies.first(where: { $0.code == category.currencyCode }),
            catCurrency.exchangeRate != 0
        else {
            if category.currencyCode == "USD" {
                return 83.0
            }
            return 1.0
        }
        return catCurrency.exchangeRate / inrCurrency.exchangeRate
    }
    
    static func investedValueInINR(for asset: Asset, rate: Double, asOf date: Date? = nil) -> Double {
        if asset.holdingType.isNonUnitized {
            let invLocal = investedValue(for: asset, asOf: date)
            return invLocal * rate
        }
        let txs = date != nil ? asset.transactions.filter { $0.date <= date! } : asset.transactions
        return FifoCalculator.calculateInINR(transactions: txs, categoryExchangeRate: rate).holdings.reduce(0.0) { partialResult, lot in
            partialResult + lot.remainingUnits * lot.buyPriceINR
        }
    }
    
    static func lifetimeInvestedInINR(for asset: Asset, rate: Double) -> Double {
        if asset.holdingType.isNonUnitized {
            return lifetimeInvested(for: asset) * rate
        }
        return FifoCalculator.calculateInINR(transactions: asset.transactions, categoryExchangeRate: rate).lifetimeInvested
    }
    
    static func lifetimeRetrievedInINR(for asset: Asset, rate: Double) -> Double {
        if asset.holdingType.isNonUnitized {
            return lifetimeRetrieved(for: asset) * rate
        }
        return FifoCalculator.calculateInINR(transactions: asset.transactions, categoryExchangeRate: rate).lifetimeRetrieved
    }
    
    static func currentValueInINR(for asset: Asset, rate: Double, asOf date: Date? = nil) -> Double {
        if asset.holdingType.isNonUnitized {
            return currentValue(for: asset, asOf: date) * rate
        }
        let txs = date != nil ? asset.transactions.filter { $0.date <= date! } : asset.transactions
        return totalUnits(for: txs) * asset.currentPrice * rate
    }
    
    static func unrealizedGainLossInINR(for asset: Asset, rate: Double) -> Double {
        currentValueInINR(for: asset, rate: rate) - investedValueInINR(for: asset, rate: rate)
    }
    
    static func lifetimeDividendInINR(for asset: Asset, rate: Double) -> Double {
        asset.transactions.filter { $0.type == .dividend || $0.rawType.uppercased().contains("DIVIDEND") }.reduce(0.0) { sum, tx in
            let txRate = tx.inrExchangeRate ?? rate
            return sum + (tx.amount * txRate)
        }
    }
    
    static func cashFlowsInINR(for asset: Asset, rate: Double, mode: XirrMode = .lifetime, valuationDate: Date = Date()) -> [CashFlow] {
        if mode == .active {
            return activeCashFlowsInINR(for: asset, rate: rate, valuationDate: valuationDate)
        } else {
            return lifetimeCashFlowsInINR(for: asset, rate: rate, valuationDate: valuationDate)
        }
    }
    
    private static func lifetimeCashFlowsInINR(for asset: Asset, rate: Double, valuationDate: Date = Date()) -> [CashFlow] {
        let transactions = orderedTransactions(asset.transactions)
        var cashFlows: [CashFlow] = []
        
        for tx in transactions {
            let cfg = tx.config
            let txRate = tx.inrExchangeRate ?? rate
            let amountINR = tx.amount * txRate
            let uRaw = tx.rawType.uppercased()
            
            if cfg.cashDirection == .outflow {
                cashFlows.append(CashFlow(amount: -amountINR, date: tx.date))
            } else if cfg.cashDirection == .inflow || cfg.cashDirection == .internalAccrual || tx.type == .dividend || uRaw.contains("DIVIDEND") || uRaw.contains("INTEREST") || uRaw.contains("COUPON") {
                cashFlows.append(CashFlow(amount: amountINR, date: tx.date))
            }
        }
        
        let currValINR = currentValueInINR(for: asset, rate: rate)
        if currValINR > 0 && !isSoldOff(asset) {
            cashFlows.append(CashFlow(amount: currValINR, date: valuationDate))
        }
        
        return cashFlows
    }
    
    private static func activeCashFlowsInINR(for asset: Asset, rate: Double, valuationDate: Date = Date()) -> [CashFlow] {
        let hasSellTx = asset.transactions.contains { $0.type == .sell || $0.rawType.uppercased().contains("SELL") }
        if asset.holdingType.isNonUnitized || !hasSellTx {
            return lifetimeCashFlowsInINR(for: asset, rate: rate, valuationDate: valuationDate)
        }
        
        let fifoResult = FifoCalculator.calculateInINR(transactions: asset.transactions, categoryExchangeRate: rate)
        let holdings = fifoResult.holdings
        guard !holdings.isEmpty else { return [] }
        
        var cashFlows: [CashFlow] = []
        
        for lot in holdings {
            let costINR = lot.remainingUnits * lot.buyPriceINR
            cashFlows.append(CashFlow(amount: -costINR, date: lot.date))
        }
        
        if let oldestActiveDate = holdings.map({ $0.date }).min() {
            let divTxs = asset.transactions.filter {
                ($0.type == .dividend || $0.rawType.uppercased().contains("DIVIDEND") || $0.rawType.uppercased().contains("INTEREST") || $0.rawType.uppercased().contains("COUPON")) && $0.date >= oldestActiveDate
            }
            for tx in divTxs {
                let txRate = tx.inrExchangeRate ?? rate
                cashFlows.append(CashFlow(amount: tx.amount * txRate, date: tx.date))
            }
        }
        
        let currValINR = currentValueInINR(for: asset, rate: rate)
        if currValINR > 0 && !isSoldOff(asset) {
            cashFlows.append(CashFlow(amount: currValINR, date: valuationDate))
        }
        
        return cashFlows
    }
    
    static func xirrInINR(for asset: Asset, rate: Double, mode: XirrMode = .lifetime, valuationDate: Date = Date()) -> Double? {
        XirrCalculator.calculateXirr(cashFlows: cashFlowsInINR(for: asset, rate: rate, mode: mode, valuationDate: valuationDate))
    }
    
    // MARK: - Transaction Count Helpers
    
    struct TransactionCounts {
        let buyCount: Int
        let sellCount: Int
        let rebalancedSellCount: Int
        let cashedOutSellCount: Int
        let unclassifiedSellCount: Int
        let dividendCount: Int
        let totalCount: Int
        
        var buyPercentage: Double {
            let total = buyCount + sellCount
            return total > 0 ? (Double(buyCount) / Double(total)) * 100.0 : 100.0
        }
        
        var disciplineRatioText: String {
            if buyCount + sellCount == 0 { return "No Trades" }
            if sellCount == 0 { return "100% Buy / Contribution" }
            if rebalancedSellCount > 0 && cashedOutSellCount == 0 {
                return String(format: "%.0f%% Buy / Rebalance (0%% Cashed Out)", buyPercentage)
            }
            return String(format: "%.0f%% Inflow / %.0f%% Outflow", buyPercentage, 100.0 - buyPercentage)
        }
    }
    
    struct RebalancedFlowSummary {
        let totalBuyVolume: Double
        let totalSellVolume: Double
        let reinvestedSellVolume: Double
        let cashedOutSellVolume: Double
        let rebalancedVolume: Double
        let newInvestmentInflow: Double
        let netCashFlow: Double
        let buyCount: Int
        let sellCount: Int
        let rebalancedSellCount: Int
        let cashedOutSellCount: Int
        let unclassifiedSellCount: Int
        let dividendCount: Int
    }
    
    static func calculateFlowSummary(
        transactions: [AssetTransaction],
        rateProvider: ((AssetTransaction) -> Double)? = nil
    ) -> RebalancedFlowSummary {
        var buyVol = 0.0
        var sellVol = 0.0
        var reinvestedSellVol = 0.0
        var cashedOutSellVol = 0.0
        var buyCount = 0
        var sellCount = 0
        var rebalSellCount = 0
        var cashOutSellCount = 0
        var unclassifiedSellCount = 0
        var divCount = 0
        
        for tx in transactions {
            let rate = rateProvider?(tx) ?? 1.0
            let amount = (tx.config.isUnitBased ? (tx.units * tx.pricePerUnit) : tx.amount) * rate
            
            if tx.type == .dividend || tx.rawType.uppercased().contains("DIVIDEND") {
                divCount += 1
            } else if tx.type == .buy || tx.config.cashDirection == .outflow {
                buyVol += amount
                buyCount += 1
            } else if tx.type == .sell || tx.config.cashDirection == .inflow {
                sellVol += amount
                sellCount += 1
                if tx.isCapitalReinvested {
                    reinvestedSellVol += amount
                    rebalSellCount += 1
                } else {
                    cashedOutSellVol += amount
                    cashOutSellCount += 1
                }
                if tx.isReinvested == nil {
                    unclassifiedSellCount += 1
                }
            } else {
                divCount += 1
            }
        }
        
        let rebalancedVol = reinvestedSellVol > 0 ? (buyVol > 0 ? min(buyVol, reinvestedSellVol) : reinvestedSellVol) : 0.0
        let newInvestmentInflow = max(0.0, buyVol - reinvestedSellVol)
        let netCashFlow = newInvestmentInflow - cashedOutSellVol
        
        return RebalancedFlowSummary(
            totalBuyVolume: buyVol,
            totalSellVolume: sellVol,
            reinvestedSellVolume: reinvestedSellVol,
            cashedOutSellVolume: cashedOutSellVol,
            rebalancedVolume: rebalancedVol,
            newInvestmentInflow: newInvestmentInflow,
            netCashFlow: netCashFlow,
            buyCount: buyCount,
            sellCount: sellCount,
            rebalancedSellCount: rebalSellCount,
            cashedOutSellCount: cashOutSellCount,
            unclassifiedSellCount: unclassifiedSellCount,
            dividendCount: divCount
        )
    }
    
    static func transactionCounts(
        for transactions: [AssetTransaction],
        year: Int? = nil,
        month: Int? = nil
    ) -> TransactionCounts {
        let calendar = Calendar.current
        let filtered = transactions.filter { tx in
            if let y = year {
                let txYear = calendar.component(.year, from: tx.date)
                if txYear != y { return false }
            }
            if let m = month {
                let txMonth = calendar.component(.month, from: tx.date)
                if txMonth != m { return false }
            }
            return true
        }
        
        var buy = 0
        var sell = 0
        var rebalSell = 0
        var cashOutSell = 0
        var unclassifiedSell = 0
        var div = 0
        
        for tx in filtered {
            if tx.type == .dividend || tx.rawType.uppercased().contains("DIVIDEND") {
                div += 1
            } else if tx.config.cashDirection == .outflow {
                buy += 1
            } else if tx.config.cashDirection == .inflow || tx.type == .sell {
                sell += 1
                if tx.isCapitalReinvested {
                    rebalSell += 1
                } else {
                    cashOutSell += 1
                }
                if tx.isReinvested == nil {
                    unclassifiedSell += 1
                }
            } else {
                div += 1
            }
        }
        
        return TransactionCounts(
            buyCount: buy,
            sellCount: sell,
            rebalancedSellCount: rebalSell,
            cashedOutSellCount: cashOutSell,
            unclassifiedSellCount: unclassifiedSell,
            dividendCount: div,
            totalCount: buy + sell + div
        )
    }
    
    // MARK: - Investment Recency Helpers
    
    enum InvestmentRecencyStatus: String, CaseIterable, Identifiable {
        case active = "Active (<= 30d)"
        case moderate = "Moderate (30-90d)"
        case dormant = "Stale (> 90d)"
        case never = "Never Invested"
        
        var id: String { rawValue }
        
        var title: String {
            switch self {
            case .active: return "Active"
            case .moderate: return "Moderate"
            case .dormant: return "Stale"
            case .never: return "Never"
            }
        }
        
        var shortLabel: String {
            switch self {
            case .active: return "<= 30d"
            case .moderate: return "30-90d"
            case .dormant: return "> 90d"
            case .never: return "Never"
            }
        }
        
        var color: Color {
            switch self {
            case .active: return .green
            case .moderate: return .orange
            case .dormant: return .red
            case .never: return .gray
            }
        }
    }
    
    static func lastInvestedTransaction(for asset: Asset) -> AssetTransaction? {
        asset.transactions
            .filter { $0.type == .buy || $0.config.cashDirection == .outflow }
            .max(by: { $0.date < $1.date })
    }
    
    static func daysSinceLastInvestment(for asset: Asset) -> Int? {
        guard let lastTx = lastInvestedTransaction(for: asset) else { return nil }
        return Calendar.current.dateComponents([.day], from: lastTx.date, to: Date()).day
    }
    
    static func lastInvestedFormattedText(for asset: Asset) -> String {
        guard let lastTx = lastInvestedTransaction(for: asset), let days = daysSinceLastInvestment(for: asset) else {
            return "Never Invested"
        }
        let dateStr = lastTx.date.formatted(date: .abbreviated, time: .omitted)
        if days == 0 {
            return "Today (\(dateStr))"
        } else if days == 1 {
            return "Yesterday (\(dateStr))"
        } else if days < 30 {
            return "\(days) days ago (\(dateStr))"
        } else if days < 365 {
            let months = days / 30
            let remDays = days % 30
            if remDays > 0 && months < 3 {
                return "\(months) mo \(remDays)d ago (\(dateStr))"
            }
            return "\(months) mo ago (\(dateStr))"
        } else {
            let yrs = days / 365
            let mos = (days % 365) / 30
            if mos > 0 {
                return "\(yrs) yr \(mos) mo ago (\(dateStr))"
            }
            return "\(yrs) yr ago (\(dateStr))"
        }
    }
    
    static func recencyStatus(for asset: Asset) -> InvestmentRecencyStatus {
        guard let days = daysSinceLastInvestment(for: asset) else { return .never }
        if days <= 30 { return .active }
        if days <= 90 { return .moderate }
        return .dormant
    }
    
    // MARK: - Tax Classification Helpers
    
    struct TaxBadgeInfo {
        let classification: TaxClassification
        let label: String
        let fullLabel: String
        let isLTCG: Bool
        let daysHeld: Int
        var isRealizedAtSale: Bool = false
    }
    
    static func taxBadgeInfo(
        for tx: AssetTransaction,
        asset: Asset,
        fifoDetail: TransactionFifoDetail? = nil
    ) -> TaxBadgeInfo? {
        guard tx.type == .buy || tx.config.cashDirection == .outflow else { return nil }
        
        let thresholdMonths: Int = {
            if let custom = asset.category?.ltcgMonths { return custom }
            if asset.taxCountry == .us || asset.category?.currencyCode == "USD" { return 24 }
            if asset.taxAssetType == .equity { return 12 }
            return 36
        }()
        let yrText = (thresholdMonths % 12 == 0) ? "\(thresholdMonths / 12)yr" : "\(thresholdMonths)mo"
        
        let isFullySold = (tx.type == .buy && fifoDetail?.buyStatus == .fullySold)
        
        if isFullySold {
            if let matches = fifoDetail?.matchedBuyLots, !matches.isEmpty {
                var ltcgUnits = 0.0
                var stcgUnits = 0.0
                var slabUnits = 0.0
                var totalUnits = 0.0
                var totalWeightedDays = 0.0
                
                for match in matches {
                    let matchTax = FifoCalculator.determineTaxClass(
                        country: asset.taxCountry,
                        assetType: asset.taxAssetType,
                        buyDate: match.buyDate,
                        valuationDate: match.sellDate,
                        slabRate: 0.30,
                        ltcgThresholdMonths: thresholdMonths
                    )
                    
                    let u = match.unitsTaken > 0 ? match.unitsTaken : 1.0
                    totalUnits += u
                    totalWeightedDays += Double(match.holdingDays) * u
                    
                    switch matchTax.classification {
                    case .ltcg:
                        ltcgUnits += u
                    case .stcg:
                        stcgUnits += u
                    case .slab:
                        slabUnits += u
                    }
                }
                
                let avgDays = totalUnits > 0 ? Int(totalWeightedDays / totalUnits) : 0
                
                if asset.taxAssetType == .debt || slabUnits == totalUnits {
                    return TaxBadgeInfo(
                        classification: .slab,
                        label: "Slab",
                        fullLabel: "Slab Rate at Sale",
                        isLTCG: false,
                        daysHeld: avgDays,
                        isRealizedAtSale: true
                    )
                } else if ltcgUnits > 0 && stcgUnits > 0 {
                    let isDominantLTCG = ltcgUnits >= stcgUnits
                    return TaxBadgeInfo(
                        classification: isDominantLTCG ? .ltcg : .stcg,
                        label: "STCG / LTCG",
                        fullLabel: "Mixed at Sale (STCG / LTCG)",
                        isLTCG: isDominantLTCG,
                        daysHeld: avgDays,
                        isRealizedAtSale: true
                    )
                } else if ltcgUnits > 0 {
                    return TaxBadgeInfo(
                        classification: .ltcg,
                        label: "LTCG",
                        fullLabel: "LTCG at Sale (>\(yrText))",
                        isLTCG: true,
                        daysHeld: avgDays,
                        isRealizedAtSale: true
                    )
                } else {
                    return TaxBadgeInfo(
                        classification: .stcg,
                        label: "STCG",
                        fullLabel: "STCG at Sale (<\(yrText))",
                        isLTCG: false,
                        daysHeld: avgDays,
                        isRealizedAtSale: true
                    )
                }
            } else {
                let sellDate = asset.transactions
                    .filter { $0.type == .sell && $0.date >= tx.date }
                    .min(by: { $0.date < $1.date })?.date ?? tx.date
                
                let days = max(0, Calendar.current.dateComponents([.day], from: tx.date, to: sellDate).day ?? 0)
                let taxDetails = FifoCalculator.determineTaxClass(
                    country: asset.taxCountry,
                    assetType: asset.taxAssetType,
                    buyDate: tx.date,
                    valuationDate: sellDate,
                    slabRate: 0.30,
                    ltcgThresholdMonths: thresholdMonths
                )
                let isLTCG = (taxDetails.classification == .ltcg)
                let label = isLTCG ? "LTCG" : (taxDetails.classification == .stcg ? "STCG" : "Slab")
                let fullLabel = isLTCG ? "LTCG at Sale (>\(yrText))" : (taxDetails.classification == .stcg ? "STCG at Sale (<\(yrText))" : "Slab Rate at Sale")
                
                return TaxBadgeInfo(
                    classification: taxDetails.classification,
                    label: label,
                    fullLabel: fullLabel,
                    isLTCG: isLTCG,
                    daysHeld: days,
                    isRealizedAtSale: true
                )
            }
        }
        
        let days = Calendar.current.dateComponents([.day], from: tx.date, to: Date()).day ?? 0
        let taxDetails = FifoCalculator.determineTaxClass(
            country: asset.taxCountry,
            assetType: asset.taxAssetType,
            buyDate: tx.date,
            valuationDate: Date(),
            slabRate: 0.30,
            ltcgThresholdMonths: thresholdMonths
        )
        
        let isLTCG = (taxDetails.classification == .ltcg)
        let label = isLTCG ? "LTCG" : (taxDetails.classification == .stcg ? "STCG" : "Slab")
        let fullLabel = isLTCG ? "LTCG (>\(yrText))" : (taxDetails.classification == .stcg ? "STCG (<\(yrText))" : "Slab Rate")
        
        return TaxBadgeInfo(
            classification: taxDetails.classification,
            label: label,
            fullLabel: fullLabel,
            isLTCG: isLTCG,
            daysHeld: days,
            isRealizedAtSale: false
        )
    }
    
    // MARK: - Broker Allocation Breakdown
    
    struct BrokerAllocationAssetItem: Identifiable {
        var id: PersistentIdentifier { asset.persistentModelID }
        let asset: Asset
        let value: Double
    }
    
    struct BrokerAllocationItem: Identifiable {
        var id: String { brokerName }
        let brokerName: String
        let totalValue: Double
        let assets: [BrokerAllocationAssetItem]
    }
    
    /// Computes FIFO-accurate broker-level value allocation across active assets in a category.
    static func brokerAllocation(
        for assets: [Asset],
        isConversionActive: Bool,
        rate: Double
    ) -> [BrokerAllocationItem] {
        let factor = isConversionActive ? rate : 1.0
        var brokerTotals: [String: Double] = [:]
        var brokerAssetsMap: [String: [PersistentIdentifier: (asset: Asset, value: Double)]] = [:]
        
        for asset in assets where !isSoldOff(asset) {
            if asset.holdingType.isNonUnitized {
                let val = currentValue(for: asset) * factor
                guard val > 0 else { continue }
                let resolvedBroker: String = {
                    if let name = asset.broker?.name, !name.isEmpty { return name }
                    if let txBroker = orderedTransactions(asset.transactions).last(where: { $0.broker != nil })?.broker?.name,
                       !txBroker.isEmpty {
                        return txBroker
                    }
                    if !asset.institutionName.isEmpty { return asset.institutionName }
                    return "Unassigned"
                }()
                brokerTotals[resolvedBroker, default: 0.0] += val
                var assetEntry = brokerAssetsMap[resolvedBroker, default: [:]][asset.persistentModelID] ?? (asset, 0.0)
                assetEntry.value += val
                brokerAssetsMap[resolvedBroker, default: [:]][asset.persistentModelID] = assetEntry
                continue
            }
            
            guard asset.currentPrice > 0 else { continue }
            let sortedTx = orderedTransactions(asset.transactions)
            var lots: [(remainingUnits: Double, brokerId: PersistentIdentifier?, brokerName: String?)] = []
            
            for tx in sortedTx {
                switch tx.type {
                case .buy:
                    guard tx.units > 0 else { continue }
                    lots.append((tx.units, tx.broker?.persistentModelID, tx.broker?.name))
                case .sell:
                    var unitsToSell = tx.units
                    guard unitsToSell > 0 else { continue }
                    if let sellBrokerId = tx.broker?.persistentModelID {
                        for i in lots.indices where lots[i].remainingUnits > 0 && lots[i].brokerId == sellBrokerId {
                            if unitsToSell <= 0 { break }
                            let taken = min(unitsToSell, lots[i].remainingUnits)
                            lots[i].remainingUnits -= taken
                            unitsToSell -= taken
                        }
                    }
                    for i in lots.indices where lots[i].remainingUnits > 0 {
                        if unitsToSell <= 0 { break }
                        let taken = min(unitsToSell, lots[i].remainingUnits)
                        lots[i].remainingUnits -= taken
                        unitsToSell -= taken
                    }
                case .dividend:
                    break
                }
            }
            
            var perAssetBrokerVal: [String: Double] = [:]
            for lot in lots where lot.remainingUnits > 0.000001 {
                let val = lot.remainingUnits * asset.currentPrice * factor
                guard val > 0 else { continue }
                let bName = (lot.brokerName?.isEmpty == false ? lot.brokerName! : nil)
                    ?? (asset.broker?.name.isEmpty == false ? asset.broker?.name : nil)
                    ?? "Unassigned"
                perAssetBrokerVal[bName, default: 0.0] += val
            }
            
            for (bName, val) in perAssetBrokerVal {
                brokerTotals[bName, default: 0.0] += val
                var assetEntry = brokerAssetsMap[bName, default: [:]][asset.persistentModelID] ?? (asset, 0.0)
                assetEntry.value += val
                brokerAssetsMap[bName, default: [:]][asset.persistentModelID] = assetEntry
            }
        }
        
        return brokerTotals
            .filter { $0.value > 0 }
            .map { bName, total in
                let rawValues = brokerAssetsMap[bName].map { Array($0.values) } ?? []
                let items = rawValues
                    .map { BrokerAllocationAssetItem(asset: $0.asset, value: $0.value) }
                    .sorted { $0.value > $1.value }
                return BrokerAllocationItem(brokerName: bName, totalValue: total, assets: items)
            }
            .sorted { $0.totalValue > $1.totalValue }
    }
}
