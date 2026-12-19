//
//  ConsolidatedPassiveIncomeSection.swift
//  PortfolioTracker
//
//  Consolidated passive income analytics across Bank Savings Interest, FD Interest,
//  Bond Interest, Dividend Income, REIT Distributions, and Other Investment Income.
//

import SwiftUI
import Charts

struct ConsolidatedPassiveIncomeSection: View {
    let bankEntries: [PassiveIncomeEntry]
    let assetTransactions: [AssetTransaction]
    let currencies: [Currency]
    
    @State private var isExpanded = true
    @AppStorage(PassiveIncomePreferences.Keys.includeDividends) private var includeDividends = true
    @AppStorage(PassiveIncomePreferences.Keys.includeInterest) private var includeInterest = true
    @AppStorage(PassiveIncomePreferences.Keys.includeEpfIncome) private var includeEpfIncome = true
    @AppStorage(PassiveIncomePreferences.Keys.includeBenefitsAndOther) private var includeBenefitsAndOther = true
    @AppStorage(PassiveIncomePreferences.Keys.includeBankSavingsInterest) private var includeBankSavingsInterest = true
    @AppStorage(PassiveIncomePreferences.Keys.includeBankPeriodicFdInterest) private var includeBankPeriodicFdInterest = true
    @AppStorage(PassiveIncomePreferences.Keys.includeBankMaturityFdInterest) private var includeBankMaturityFdInterest = true
    
    private struct AnalyticsSnapshot {
        let thisMonthTotal: Double
        let thisQuarterTotal: Double
        let currentFY: String
        let currentFYTotal: Double
        let previousFYTotal: Double
        let lifetimeTotal: Double
        let averageMonthlyLifetime: Double
        let fyGrowthRatePercent: Double?
        let categoryBreakdown: [(category: ConsolidatedPassiveIncomeCategory, total: Double)]
        let fyComparisonRows: [(fy: String, bankInterest: Double, investmentIncome: Double, total: Double)]
    }
    
    private func computeAnalytics() -> AnalyticsSnapshot {
        _ = (includeDividends, includeInterest, includeEpfIncome, includeBenefitsAndOther,
             includeBankSavingsInterest, includeBankPeriodicFdInterest, includeBankMaturityFdInterest)
        let records = BankingPortfolioIntegration.consolidatedIncomeRecords(
            bankEntries: bankEntries,
            assetTransactions: assetTransactions,
            currencies: currencies
        )
        let now = Date()
        let calendar = Calendar.current
        let curYear = calendar.component(.year, from: now)
        let curMonth = calendar.component(.month, from: now)
        let curQuarter = (curMonth - 1) / 3
        let currentFY = BankingCalculator.indianFinancialYear(for: now, calendar: calendar)
        let prevStartYr = BankingCalculator.indianFYStartYear(for: now, calendar: calendar) - 1
        let previousFY = String(format: "FY %d-%02d", prevStartYr, (prevStartYr + 1) % 100)
        
        var thisMonthTotal = 0.0
        var thisQuarterTotal = 0.0
        var currentFYTotal = 0.0
        var previousFYTotal = 0.0
        var lifetimeTotal = 0.0
        var earliestDate: Date?
        var catTotals: [ConsolidatedPassiveIncomeCategory: Double] = [:]
        var fyMap: [String: (bank: Double, investment: Double)] = [:]
        
        for record in records {
            let amt = record.grossAmountINR
            lifetimeTotal += amt
            if earliestDate == nil || record.date < earliestDate! {
                earliestDate = record.date
            }
            
            let recYear = calendar.component(.year, from: record.date)
            let recMonth = calendar.component(.month, from: record.date)
            if recYear == curYear {
                if recMonth == curMonth {
                    thisMonthTotal += amt
                }
                if ((recMonth - 1) / 3) == curQuarter {
                    thisQuarterTotal += amt
                }
            }
            
            if record.financialYear == currentFY {
                currentFYTotal += amt
            } else if record.financialYear == previousFY {
                previousFYTotal += amt
            }
            
            catTotals[record.category, default: 0.0] += amt
            var fyEntry = fyMap[record.financialYear] ?? (0.0, 0.0)
            if record.isBankingModuleEntry {
                fyEntry.bank += amt
            } else {
                fyEntry.investment += amt
            }
            fyMap[record.financialYear] = fyEntry
        }
        
        let averageMonthlyLifetime: Double = {
            guard let earliest = earliestDate else { return 0.0 }
            let months = max(1, (calendar.dateComponents([.month], from: earliest, to: now).month ?? 0) + 1)
            return lifetimeTotal / Double(months)
        }()
        
        let fyGrowthRatePercent: Double? = previousFYTotal > 0
            ? ((currentFYTotal - previousFYTotal) / previousFYTotal) * 100.0
            : nil
        
        let categoryBreakdown = ConsolidatedPassiveIncomeCategory.allCases.compactMap { cat -> (category: ConsolidatedPassiveIncomeCategory, total: Double)? in
            let sum = catTotals[cat] ?? 0.0
            return sum > 0 ? (cat, sum) : nil
        }
        
        let fyComparisonRows = fyMap.keys.sorted().map { fy in
            let entry = fyMap[fy] ?? (0.0, 0.0)
            return (fy, entry.bank, entry.investment, entry.bank + entry.investment)
        }
        
        return AnalyticsSnapshot(
            thisMonthTotal: thisMonthTotal,
            thisQuarterTotal: thisQuarterTotal,
            currentFY: currentFY,
            currentFYTotal: currentFYTotal,
            previousFYTotal: previousFYTotal,
            lifetimeTotal: lifetimeTotal,
            averageMonthlyLifetime: averageMonthlyLifetime,
            fyGrowthRatePercent: fyGrowthRatePercent,
            categoryBreakdown: categoryBreakdown,
            fyComparisonRows: fyComparisonRows
        )
    }
    
    var body: some View {
        let analytics = computeAnalytics()
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("CONSOLIDATED PASSIVE INCOME")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.1)
                            .foregroundStyle(AppTheme.accent)
                        Text("All Sources (Banking + Investments)")
                            .font(.headline)
                            .foregroundStyle(.primary)
                    }
                    Spacer()
                    Text("₹\(analytics.lifetimeTotal.formattedCompact)")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.profit)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            
            if isExpanded {
                Divider()
                
                // KPI Metrics Grid
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    metricTile("This Month", "₹\(analytics.thisMonthTotal.formattedCompact)")
                    metricTile("This Quarter", "₹\(analytics.thisQuarterTotal.formattedCompact)")
                    metricTile(analytics.currentFY, "₹\(analytics.currentFYTotal.formattedCompact)")
                    metricTile("Avg Monthly", "₹\(analytics.averageMonthlyLifetime.formattedCompact)")
                    metricTile("Lifetime", "₹\(analytics.lifetimeTotal.formattedCompact)")
                    metricTile(
                        "FY Growth",
                        analytics.fyGrowthRatePercent.map { String(format: "%+.1f%%", $0) } ?? "N/A",
                        valueColor: (analytics.fyGrowthRatePercent ?? 0) >= 0 ? AppTheme.profit : AppTheme.loss
                    )
                }
                
                // 6-Category Consolidated Breakdown
                if !analytics.categoryBreakdown.isEmpty {
                    Divider()
                    Text("Income by Category (Lifetime)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    
                    ForEach(analytics.categoryBreakdown, id: \.category.id) { item in
                        let pct = analytics.lifetimeTotal > 0 ? (item.total / analytics.lifetimeTotal) * 100.0 : 0.0
                        HStack {
                            Text(item.category.rawValue)
                                .font(.caption.weight(.medium))
                            Spacer()
                            Text("\(pct.formatted1)%")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text("₹\(item.total.formattedComma)")
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(AppTheme.profit)
                        }
                    }
                }
                
                // Financial-Year Comparison Chart
                if !analytics.fyComparisonRows.isEmpty {
                    Divider()
                    Text("Financial-Year Comparison (Apr–Mar)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    
                    Chart(analytics.fyComparisonRows, id: \.fy) { row in
                        BarMark(
                            x: .value("FY", row.fy),
                            y: .value("Bank Interest", row.bankInterest)
                        )
                        .foregroundStyle(AppTheme.accent)
                        
                        BarMark(
                            x: .value("FY", row.fy),
                            y: .value("Investments", row.investmentIncome)
                        )
                        .foregroundStyle(AppTheme.profit)
                    }
                    .chartForegroundStyleScale([
                        "Bank Interest": AppTheme.accent,
                        "Investments": AppTheme.profit
                    ])
                    .chartLegend(position: .bottom)
                    .chartYAxis {
                        AxisMarks { val in
                            AxisGridLine()
                            if let d = val.as(Double.self) {
                                AxisValueLabel { Text(d.formattedCompactChart(currencyCode: "INR")).font(.caption2) }
                            }
                        }
                    }
                    .frame(height: 170)
                }
            }
        }
        .modifier(AppTheme.cardStyle())
    }
    
    private func metricTile(_ title: String, _ value: String, valueColor: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color(.tertiarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
