//
//  BankingPortfolioIntegration.swift
//  PortfolioTracker
//
//  Portfolio valuation, net worth, asset allocation, historical snapshot,
//  and consolidated passive income integration for Bank Accounts & Fixed Deposits.
//

import Foundation
import SwiftData

enum ConsolidatedPassiveIncomeCategory: String, CaseIterable, Identifiable {
    case bankSavingsInterest = "Bank Savings Interest"
    case fdInterest = "FD Interest"
    case bondInterest = "Bond Interest"
    case dividendIncome = "Dividend Income"
    case reitDistributions = "REIT Distributions"
    case otherInvestmentIncome = "Other Investment Income"
    
    var id: String { rawValue }
}

struct ConsolidatedIncomeRecord: Identifiable {
    let id: String
    let date: Date
    let financialYear: String
    let category: ConsolidatedPassiveIncomeCategory
    let sourceName: String
    let subtitle: String
    let grossAmountINR: Double
    let tdsAmountINR: Double
    let netAmountINR: Double
    let isBankingModuleEntry: Bool
}

enum BankingPortfolioIntegration {
    
    // MARK: - Portfolio Valuation & Net Worth (INR)
    
    static func activeBankAccounts(from accounts: [BankAccount]) -> [BankAccount] {
        accounts.filter { $0.status != .archived }
    }
    
    static func totalBankBalance(accounts: [BankAccount], asOf date: Date? = nil) -> Decimal {
        accounts
            .filter { $0.status != .archived }
            .reduce(Decimal.zero) { $0 + BankingCalculator.accountBalance(for: $1, asOf: date) }
            .rounded(scale: 2)
    }
    
    static func savingsBalance(accounts: [BankAccount], asOf date: Date? = nil) -> Decimal {
        accounts
            .filter { $0.status != .archived && $0.accountType != .current }
            .reduce(Decimal.zero) { $0 + BankingCalculator.accountBalance(for: $1, asOf: date) }
            .rounded(scale: 2)
    }
    
    static func currentAccountBalance(accounts: [BankAccount], asOf date: Date? = nil) -> Decimal {
        accounts
            .filter { $0.status != .archived && $0.accountType == .current }
            .reduce(Decimal.zero) { $0 + BankingCalculator.accountBalance(for: $1, asOf: date) }
            .rounded(scale: 2)
    }
    
    static func totalFDPrincipal(fixedDeposits: [FixedDeposit], asOf date: Date? = nil) -> Decimal {
        fixedDeposits
            .filter { fd in
                if let cutoff = date {
                    let booked = fd.bookingDate <= cutoff
                    let stillOpen = fd.closedAt == nil || fd.closedAt! > cutoff
                    return booked && (fd.status.isOpen ? stillOpen : (fd.closedAt != nil && fd.closedAt! > cutoff))
                }
                return fd.status.isOpen
            }
            .reduce(Decimal.zero) { $0 + $1.principalAmount }
            .rounded(scale: 2)
    }
    
    static func totalFDCurrentValue(fixedDeposits: [FixedDeposit], asOf date: Date = Date()) -> Decimal {
        fixedDeposits
            .reduce(Decimal.zero) { $0 + BankingCalculator.currentFDValue(for: $1, asOf: date) }
            .rounded(scale: 2)
    }
    
    static func totalFDExpectedInterest(fixedDeposits: [FixedDeposit]) -> Decimal {
        fixedDeposits
            .filter { $0.status.isOpen }
            .reduce(Decimal.zero) { $0 + $1.expectedTotalInterest }
            .rounded(scale: 2)
    }
    
    static func totalCreditCardOutstanding(cards: [CreditCard], asOf date: Date? = nil) -> Decimal {
        cards
            .filter { $0.status != .closed }
            .reduce(Decimal.zero) { $0 + $1.outstandingBalance(asOf: date) }
            .rounded(scale: 2)
    }
    
    static func totalBankingAssetsINR(
        accounts: [BankAccount],
        fixedDeposits: [FixedDeposit],
        creditCards: [CreditCard] = [],
        asOf date: Date? = nil
    ) -> Double {
        let bank = totalBankBalance(accounts: accounts, asOf: date)
        let fds = totalFDCurrentValue(fixedDeposits: fixedDeposits, asOf: date ?? Date())
        let ccDues = totalCreditCardOutstanding(cards: creditCards, asOf: date)
        return (bank + fds - ccDues).doubleValue
    }
    
    // MARK: - Interest Income Metrics
    
    static func totalInterestEarned(
        entries: [PassiveIncomeEntry],
        financialYear: String? = nil,
        useNetAfterTDS: Bool = false
    ) -> Decimal {
        entries
            .filter { entry in
                guard entry.isValidBankPassiveIncome else { return false }
                guard let fy = financialYear else { return true }
                return entry.financialYear == fy
            }
            .reduce(Decimal.zero) { sum, entry in
                sum + (useNetAfterTDS ? entry.netAmount : entry.grossAmount)
            }
            .rounded(scale: 2)
    }
    
    static func interestEarnedForAccount(
        _ account: BankAccount,
        entries: [PassiveIncomeEntry],
        financialYear: String? = nil
    ) -> Decimal {
        entries
            .filter { entry in
                entry.isValidBankPassiveIncome &&
                entry.bankAccount?.id == account.id &&
                (financialYear == nil || entry.financialYear == financialYear)
            }
            .reduce(Decimal.zero) { $0 + $1.grossAmount }
            .rounded(scale: 2)
    }
    
    // MARK: - FD Maturity Buckets & Alerts
    
    static func fdsMaturingWithin(days: Int, from allFDs: [FixedDeposit], asOf date: Date = Date()) -> [FixedDeposit] {
        let start = Calendar.current.startOfDay(for: date)
        return allFDs.filter { fd in
            guard fd.status.isOpen else { return false }
            let mat = Calendar.current.startOfDay(for: fd.maturityDate)
            let diff = BankingCalculator.daysBetween(start, mat)
            return diff >= 0 && diff <= days
        }.sorted { $0.maturityDate < $1.maturityDate }
    }
    
    static func fdsAwaitingInstructions(from allFDs: [FixedDeposit], asOf date: Date = Date()) -> [FixedDeposit] {
        let start = Calendar.current.startOfDay(for: date)
        return allFDs.filter { fd in
            guard fd.status.isOpen else { return false }
            let mat = Calendar.current.startOfDay(for: fd.maturityDate)
            return fd.status == .awaitingInstructions || mat < start
        }.sorted { $0.maturityDate < $1.maturityDate }
    }
    
    static func pendingScheduledPayouts(from allFDs: [FixedDeposit], asOf date: Date = Date()) -> [(fd: FixedDeposit, payout: FDScheduledPayout)] {
        let endOfToday = Calendar.current.date(bySettingHour: 23, minute: 59, second: 59, of: date) ?? date
        var results: [(fd: FixedDeposit, payout: FDScheduledPayout)] = []
        for fd in allFDs where fd.status.isOpen && fd.interestType == .nonCumulative && fd.payoutFrequency != .atMaturity {
            let schedule = BankingCalculator.periodicPayoutSchedule(for: fd)
            for item in schedule where !item.isPaid && item.dueDate <= endOfToday {
                results.append((fd: fd, payout: item))
            }
        }
        return results.sorted { $0.payout.dueDate < $1.payout.dueDate }
    }
    
    // MARK: - Consolidated Passive Income Classification
    
    static func classifyAssetTransaction(_ tx: AssetTransaction) -> ConsolidatedPassiveIncomeCategory {
        let raw = tx.rawType.uppercased()
        let catName = (tx.asset?.category?.name ?? "").lowercased()
        let assetName = (tx.asset?.name ?? "").lowercased()
        
        if catName.contains("reit") || catName.contains("invit") || assetName.contains("reit") || assetName.contains("invit") {
            return .reitDistributions
        }
        if raw.contains("COUPON") || catName.contains("bond") || catName.contains("ncd") || catName.contains("debenture") {
            return .bondInterest
        }
        if raw.contains("DIVIDEND") || tx.type == .dividend && !raw.contains("INTEREST") {
            return .dividendIncome
        }
        if raw.contains("INTEREST") {
            if tx.asset?.holdingType == .fixedDeposit {
                return .fdInterest
            }
            if tx.asset?.holdingType == .bankBalance {
                return .bankSavingsInterest
            }
            return .bondInterest
        }
        return .otherInvestmentIncome
    }
    
    static func consolidatedIncomeRecords(
        bankEntries: [PassiveIncomeEntry],
        assetTransactions: [AssetTransaction],
        currencies: [Currency]
    ) -> [ConsolidatedIncomeRecord] {
        var records: [ConsolidatedIncomeRecord] = []
        records.reserveCapacity(bankEntries.count + min(assetTransactions.count, 128))
        let calendar = Calendar.current
        var categoryRateCache: [PersistentIdentifier: Double] = [:]
        
        for entry in bankEntries {
            guard entry.isValidBankPassiveIncome && PassiveIncomePreferences.isBankIncomeEntryAllowed(entry) else { continue }
            let cat: ConsolidatedPassiveIncomeCategory = entry.incomeType.categoryBucket == "FD Interest"
                ? .fdInterest
                : .bankSavingsInterest
            let source = entry.linkedFDNameSnapshot ?? entry.bankAccount?.displayTitle ?? entry.bankName
            records.append(
                ConsolidatedIncomeRecord(
                    id: "bank-\(entry.id.uuidString)",
                    date: entry.creditDate,
                    financialYear: entry.financialYear,
                    category: cat,
                    sourceName: source,
                    subtitle: "\(entry.bankName) · \(entry.incomeType.rawValue)",
                    grossAmountINR: entry.grossAmount.doubleValue,
                    tdsAmountINR: entry.tdsAmount.doubleValue,
                    netAmountINR: entry.netAmount.doubleValue,
                    isBankingModuleEntry: true
                )
            )
        }
        
        for tx in assetTransactions {
            if tx.rawTypeRaw == nil && tx.type != .dividend {
                continue
            }
            let raw = tx.rawType.uppercased()
            if raw == "BUY" || raw == "SELL" || raw == "DEPOSIT" || raw == "WITHDRAWAL" ||
                raw == "MATURITY" || raw == "SURRENDER" || raw == "PREMIUM" ||
                raw.contains("EMPLOYER") || raw.contains("EMPLOYEE") || raw.contains("CONTRIBUTION") {
                continue
            }
            let asset = tx.asset
            if asset?.holdingType.isNonUnitized == true && tx.config.closesAsset {
                continue
            }
            if asset?.holdingType == .bankBalance && !raw.contains("INTEREST") {
                continue
            }
            let category = asset?.category
            let isPassive: Bool = {
                if let cat = category {
                    return cat.isPassiveTransactionType(raw) || (tx.type == .dividend && cat.isPassiveTransactionType("DIVIDEND"))
                }
                return raw.contains("DIVIDEND") || raw.contains("INTEREST") || raw.contains("COUPON") ||
                    raw.contains("BONUS") || raw.contains("SURVIVAL") || raw.contains("RENT") ||
                    raw.contains("ROYALTY") || tx.type == .dividend
            }()
            guard isPassive else { continue }
            guard PassiveIncomePreferences.isTransactionTypeAllowed(tx) else { continue }
            
            let rate: Double = {
                guard let cat = category else { return 1.0 }
                if cat.currencyCode == "INR" { return 1.0 }
                if let txRate = tx.inrExchangeRate { return txRate }
                if let cached = categoryRateCache[cat.persistentModelID] { return cached }
                let resolved = PortfolioMetrics.currentInrExchangeRate(for: cat, currencies: currencies)
                categoryRateCache[cat.persistentModelID] = resolved
                return resolved
            }()
            let rawAmt = (tx.units > 0 && tx.type == .dividend && tx.config.isUnitBased) ? (tx.units * tx.pricePerUnit) : tx.amount
            let amtINR = rawAmt * rate
            
            records.append(
                ConsolidatedIncomeRecord(
                    id: "asset-\(tx.persistentModelID)",
                    date: tx.date,
                    financialYear: BankingCalculator.indianFinancialYear(for: tx.date, calendar: calendar),
                    category: classifyAssetTransaction(tx),
                    sourceName: asset?.name ?? "Investment",
                    subtitle: "\(category?.name ?? "General") · \(tx.rawType)",
                    grossAmountINR: amtINR,
                    tdsAmountINR: 0,
                    netAmountINR: amtINR,
                    isBankingModuleEntry: false
                )
            )
        }
        
        return records.sorted { $0.date > $1.date }
    }
    
    // MARK: - Expense Analytics (Starting Dec 2026)
    
    static let expenseTrackingStartYear = 2026
    static let expenseTrackingStartMonth = 12
    
    static var expenseTrackingStartDate: Date {
        Calendar.current.date(from: DateComponents(year: expenseTrackingStartYear, month: expenseTrackingStartMonth, day: 1)) ?? Date()
    }
    
    static func monthlyExpenses(entries: [ExpenseEntry], year: Int, month: Int, calendar: Calendar = .current) -> [ExpenseEntry] {
        entries.filter {
            calendar.component(.year, from: $0.expenseDate) == year &&
            calendar.component(.month, from: $0.expenseDate) == month
        }.sorted { $0.expenseDate > $1.expenseDate }
    }
    
    static func yearlyExpenses(entries: [ExpenseEntry], year: Int, calendar: Calendar = .current) -> [ExpenseEntry] {
        entries.filter {
            calendar.component(.year, from: $0.expenseDate) == year
        }.sorted { $0.expenseDate > $1.expenseDate }
    }
    
    static func decadelyExpenses(entries: [ExpenseEntry], startYear: Int = expenseTrackingStartYear, calendar: Calendar = .current) -> [ExpenseEntry] {
        let endYear = startYear + 9
        return entries.filter {
            let y = calendar.component(.year, from: $0.expenseDate)
            return y >= startYear && y <= endYear
        }.sorted { $0.expenseDate > $1.expenseDate }
    }
    
    static func totalExpenseAmount(_ entries: [ExpenseEntry]) -> Decimal {
        entries.reduce(Decimal.zero) { $0 + $1.amount }.rounded(scale: 2)
    }
    
    static func expenseBreakdownByCategory(_ entries: [ExpenseEntry]) -> [(categoryName: String, colorHex: String, iconName: String, amount: Decimal, count: Int)] {
        var map: [String: (colorHex: String, iconName: String, amount: Decimal, count: Int)] = [:]
        for e in entries {
            let name = e.expenseCategory?.name ?? "Uncategorized"
            let hex = e.expenseCategory?.colorHex ?? "8E8E93"
            let icon = e.expenseCategory?.iconName ?? "tag.fill"
            var cur = map[name] ?? (hex, icon, Decimal.zero, 0)
            cur.amount += e.amount
            cur.count += 1
            map[name] = cur
        }
        return map.map { ($0.key, $0.value.colorHex, $0.value.iconName, $0.value.amount.rounded(scale: 2), $0.value.count) }
            .sorted { $0.amount > $1.amount }
    }
    
    static func expenseBreakdownBySource(_ entries: [ExpenseEntry]) -> [(source: ExpensePaymentSource, amount: Decimal, count: Int)] {
        ExpensePaymentSource.allCases.compactMap { src in
            let matching = entries.filter { $0.paymentSource == src }
            guard !matching.isEmpty else { return nil }
            let total = matching.reduce(Decimal.zero) { $0 + $1.amount }.rounded(scale: 2)
            return (src, total, matching.count)
        }
    }
    
    static func yearlyMonthlySpendSeries(entries: [ExpenseEntry], year: Int, calendar: Calendar = .current) -> [(month: Int, label: String, amount: Double)] {
        let formatter = DateFormatter()
        let startM = (year == expenseTrackingStartYear) ? expenseTrackingStartMonth : 1
        return (startM...12).map { m in
            let sum = entries
                .filter {
                    calendar.component(.year, from: $0.expenseDate) == year &&
                    calendar.component(.month, from: $0.expenseDate) == m
                }
                .reduce(Decimal.zero) { $0 + $1.amount }
            return (m, formatter.shortMonthSymbols[m - 1], sum.doubleValue)
        }
    }
    
    static func decadelyYearlySpendSeries(entries: [ExpenseEntry], startYear: Int = expenseTrackingStartYear, calendar: Calendar = .current) -> [(year: Int, label: String, amount: Double)] {
        (startYear...(startYear + 9)).map { yr in
            let sum = entries
                .filter { calendar.component(.year, from: $0.expenseDate) == yr }
                .reduce(Decimal.zero) { $0 + $1.amount }
            return (yr, String(yr), sum.doubleValue)
        }
    }
}
