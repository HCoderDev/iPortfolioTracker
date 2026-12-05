//
//  AssetInflowsView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct AssetInflowsView: View {
    let asset: Asset
    let displayInINR: Bool
    let currentRate: Double
    
    @State private var selectedPeriod: InflowPeriodType = .monthly
    @State private var selectedYear: Int = Calendar.current.component(.year, from: Date())
    @State private var selectedMonth: Int = Calendar.current.component(.month, from: Date())
    @State private var customStartDate: Date = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    @State private var customEndDate: Date = Date()
    
    enum InflowPeriodType: String, CaseIterable, Identifiable {
        case monthly = "Monthly"
        case yearly = "Yearly"
        case lifetime = "Lifetime"
        case custom = "Custom"
        var id: String { rawValue }
    }
    
    private var availableYears: [Int] {
        let txYears = asset.transactions.map { Calendar.current.component(.year, from: $0.date) }
        let currentYear = Calendar.current.component(.year, from: Date())
        var uniqueYears = Set(txYears)
        uniqueYears.insert(currentYear)
        return uniqueYears.sorted(by: >)
    }
    
    private var months: [Int] {
        Array(1...12)
    }
    
    private func monthName(for number: Int) -> String {
        let formatter = DateFormatter()
        return formatter.monthSymbols[number - 1]
    }
    
    private var currencySymbol: String {
        if asset.category?.currencyCode != "INR" {
            return displayInINR ? "₹" : (asset.category?.currencyCode == "USD" ? "$" : "")
        }
        return "₹"
    }
    
    private var isConversionActive: Bool {
        asset.category?.currencyCode != "INR" && displayInINR
    }
    
    private var periodTransactions: [AssetTransaction] {
        let calendar = Calendar.current
        return asset.transactions.filter { tx in
            if selectedPeriod == .lifetime {
                return true
            } else if selectedPeriod == .custom {
                let startOfDay = calendar.startOfDay(for: customStartDate)
                let endOfDay = calendar.date(bySettingHour: 23, minute: 59, second: 59, of: customEndDate) ?? customEndDate
                return tx.date >= startOfDay && tx.date <= endOfDay
            } else if selectedPeriod == .yearly {
                let year = calendar.component(.year, from: tx.date)
                return year == selectedYear
            } else {
                let year = calendar.component(.year, from: tx.date)
                let month = calendar.component(.month, from: tx.date)
                return year == selectedYear && month == selectedMonth
            }
        }.sorted(by: { $0.date > $1.date })
    }
    
    private var periodSummary: (newInvested: Double, rebalanced: Double, withdrawn: Double, netFlow: Double) {
        var buyVol = 0.0
        var reinvestedSellVol = 0.0
        var cashedOutSellVol = 0.0
        
        for tx in periodTransactions {
            let cfg = tx.config
            let rate = isConversionActive ? (tx.inrExchangeRate ?? currentRate) : 1.0
            let amount = tx.amount * rate
            
            if cfg.cashDirection == .outflow || tx.type == .buy {
                buyVol += amount
            } else if cfg.cashDirection == .inflow || tx.type == .sell {
                if tx.isCapitalReinvested {
                    reinvestedSellVol += amount
                } else {
                    cashedOutSellVol += amount
                }
            }
        }
        
        let rebalanced = reinvestedSellVol
        let newInvested = max(0.0, buyVol - reinvestedSellVol)
        let net = newInvested - cashedOutSellVol
        
        return (newInvested, rebalanced, cashedOutSellVol, net)
    }
    
    var body: some View {
        VStack(spacing: 16) {
            // Period Selector
            Picker("Period", selection: $selectedPeriod) {
                ForEach(InflowPeriodType.allCases) { period in
                    Text(period.rawValue).tag(period)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            
            // Year and Month Pickers if needed
            if selectedPeriod == .monthly || selectedPeriod == .yearly {
                HStack(spacing: 12) {
                    if selectedPeriod == .monthly {
                        Picker("Month", selection: $selectedMonth) {
                            ForEach(months, id: \.self) { m in
                                Text(monthName(for: m)).tag(m)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    
                    Picker("Year", selection: $selectedYear) {
                        ForEach(availableYears, id: \.self) { y in
                            Text(String(y)).tag(y)
                        }
                    }
                    .pickerStyle(.menu)
                }
                .padding(.horizontal)
            } else if selectedPeriod == .custom {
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
                .padding(.horizontal)
            }
            
            // Inflows / Outflows Summary Card
            VStack(spacing: 12) {
                let summary = periodSummary
                
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("New Inflows")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(currencySymbol)\(formattedVal(summary.newInvested))")
                            .font(.headline)
                            .fontWeight(.bold)
                            .foregroundStyle(AppTheme.accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    
                    if summary.rebalanced > 0 {
                        VStack(alignment: .center, spacing: 4) {
                            HStack(spacing: 3) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 9))
                                Text("Rebalanced")
                            }
                            .font(.caption)
                            .foregroundStyle(.purple)
                            
                            Text("\(currencySymbol)\(formattedVal(summary.rebalanced))")
                                .font(.headline)
                                .fontWeight(.bold)
                                .foregroundStyle(.purple)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                    
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("Withdrawn")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(currencySymbol)\(formattedVal(summary.withdrawn))")
                            .font(.headline)
                            .fontWeight(.bold)
                            .foregroundStyle(AppTheme.loss)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                
                Divider()
                
                HStack {
                    Text("Net Cash Flow (Excl. Rebalanced)")
                        .font(.subheadline)
                        .fontWeight(.medium)
                    Spacer()
                    Text("\(summary.netFlow >= 0 ? "+" : "")\(currencySymbol)\(formattedVal(summary.netFlow))")
                        .font(.headline)
                        .fontWeight(.bold)
                        .foregroundStyle(summary.netFlow >= 0 ? AppTheme.accent : AppTheme.loss)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .padding()
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
            .padding(.horizontal)
            
            // Transaction List for Selected Period
            VStack(alignment: .leading, spacing: 12) {
                Text("Period Transactions (\(periodTransactions.count))")
                    .font(.headline)
                    .padding(.horizontal)
                
                if periodTransactions.isEmpty {
                    Text("No transactions found for the selected period.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding()
                } else {
                    ForEach(periodTransactions) { tx in
                        let rate = isConversionActive ? (tx.inrExchangeRate ?? currentRate) : 1.0
                        let displayAmount = tx.amount * rate
                        let isSell = tx.isSellOrWithdrawal
                        
                        VStack(spacing: 6) {
                            HStack {
                                Image(systemName: isSell ? (tx.isCapitalReinvested ? "arrow.triangle.2.circlepath" : tx.config.iconName) : tx.config.iconName)
                                    .font(.title3)
                                    .foregroundStyle(isSell ? (tx.isCapitalReinvested ? Color.purple : AppTheme.loss) : AppTheme.accent)
                                    .frame(width: 36, height: 36)
                                    .background(Circle().fill(Color.gray.opacity(0.12)))
                                
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(tx.config.displayName)
                                            .font(.body)
                                            .fontWeight(.medium)
                                        if isSell && tx.isCapitalReinvested {
                                            Text("Rebalanced")
                                                .font(.system(size: 10, weight: .bold))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.purple.opacity(0.15))
                                                .foregroundStyle(Color.purple)
                                                .clipShape(Capsule())
                                        }
                                    }
                                    Text(tx.date.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                
                                Spacer()
                                
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("\(currencySymbol)\(formattedVal(displayAmount))")
                                        .font(.callout)
                                        .fontWeight(.semibold)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                    if isSell {
                                        Text(tx.isCapitalReinvested ? "Rebalanced (Excluded from Buy Inflows)" : "Cashed Out")
                                            .font(.caption2)
                                            .foregroundStyle(tx.isCapitalReinvested ? Color.purple : .secondary)
                                    } else {
                                        Text(tx.config.cashDirection.displayName)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            
                            // Reinvestment interactive prompt/toggle for sell transactions
                            if isSell {
                                HStack {
                                    if tx.isReinvested == nil {
                                        Text("Is capital reinvested?")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Button("Reinvest") {
                                            tx.isReinvested = true
                                        }
                                        .font(.system(size: 11, weight: .bold))
                                        .buttonStyle(.borderedProminent)
                                        .tint(.purple)
                                        .controlSize(.mini)
                                        
                                        Button("Cash Out") {
                                            tx.isReinvested = false
                                        }
                                        .font(.system(size: 11, weight: .bold))
                                        .buttonStyle(.bordered)
                                        .tint(.secondary)
                                        .controlSize(.mini)
                                    } else {
                                        Spacer()
                                        Button(action: {
                                            tx.isReinvested?.toggle()
                                        }) {
                                            HStack(spacing: 4) {
                                                Image(systemName: "arrow.2.squarepath")
                                                Text(tx.isCapitalReinvested ? "Switch to Cashed Out" : "Switch to Rebalanced")
                                            }
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .padding(.leading, 44)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 4)
                    }
                }
            }
        }
    }
    
    private func formattedVal(_ num: Double) -> String {
        let activeCode = (displayInINR || asset.category?.currencyCode == "INR") ? "INR" : (asset.category?.currencyCode ?? "INR")
        return num.formattedCompact(currencyCode: activeCode)
    }
}
