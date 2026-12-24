//
//  BankingDashboardView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData
import Charts

struct BankingDashboardView: View {
    @Environment(\.modelContext) private var modelContext
    let accounts: [BankAccount]
    let fixedDeposits: [FixedDeposit]
    let passiveIncomeEntries: [PassiveIncomeEntry]
    let onNavigateSection: (BankingSubSection) -> Void
    let onAddAccount: () -> Void
    let onCreateFD: () -> Void
    let onTransfer: () -> Void
    
    @AppStorage("fdAlertWindowDays") private var fdAlertWindowDays: Int = 30
    @State private var selectedFDForWorkflow: FixedDeposit?
    @State private var payoutAlertMessage: String?
    
    private var currentFY: String {
        BankingCalculator.indianFinancialYear(for: Date())
    }
    
    private var totalBankBalance: Decimal {
        BankingPortfolioIntegration.totalBankBalance(accounts: accounts)
    }
    
    private var totalFDPrincipal: Decimal {
        BankingPortfolioIntegration.totalFDPrincipal(fixedDeposits: fixedDeposits)
    }
    
    private var totalFDValue: Decimal {
        BankingPortfolioIntegration.totalFDCurrentValue(fixedDeposits: fixedDeposits)
    }
    
    private var totalExpectedFDInterest: Decimal {
        BankingPortfolioIntegration.totalFDExpectedInterest(fixedDeposits: fixedDeposits)
    }
    
    private var interestThisFY: Decimal {
        BankingPortfolioIntegration.totalInterestEarned(entries: passiveIncomeEntries, financialYear: currentFY)
    }
    
    private var interestLifetime: Decimal {
        BankingPortfolioIntegration.totalInterestEarned(entries: passiveIncomeEntries, financialYear: nil)
    }
    
    private var maturingInWindow: [FixedDeposit] {
        BankingPortfolioIntegration.fdsMaturingWithin(days: fdAlertWindowDays, from: fixedDeposits)
    }
    
    private var awaitingInstructions: [FixedDeposit] {
        BankingPortfolioIntegration.fdsAwaitingInstructions(from: fixedDeposits)
    }
    
    private var pendingPayouts: [(fd: FixedDeposit, payout: FDScheduledPayout)] {
        BankingPortfolioIntegration.pendingScheduledPayouts(from: fixedDeposits)
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if accounts.isEmpty && fixedDeposits.isEmpty {
                    emptyOnboardingCard
                } else {
                    // Alerts Banner
                    if !awaitingInstructions.isEmpty || !maturingInWindow.isEmpty || !pendingPayouts.isEmpty {
                        alertsSection
                    }
                    
                    // Hero Total Banking Assets Card
                    heroCard
                    
                    // 8 Summary KPI Cards Grid
                    summaryCardsGrid
                    
                    // Quick Actions Row
                    quickActionsRow
                    
                    // Charts Section (All 6 requested visualizations)
                    chartsSection
                }
            }
            .padding(16)
        }
        .sheet(item: $selectedFDForWorkflow) { fd in
            FDMaturityWorkflowSheet(fixedDeposit: fd)
        }
        .alert("Interest Payout", isPresented: Binding(
            get: { payoutAlertMessage != nil },
            set: { if !$0 { payoutAlertMessage = nil } }
        )) {
            Button("OK") { payoutAlertMessage = nil }
        } message: {
            Text(payoutAlertMessage ?? "")
        }
    }
    
    private var emptyOnboardingCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "building.columns.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(AppTheme.heroGradient)
            
            Text("Welcome to Banking & Fixed Deposits")
                .font(.title3.weight(.bold))
            
            Text("Track multiple Indian bank accounts (SBI, HDFC, Canara, Axis, TMB), manage cumulative & payout Fixed Deposits, monitor maturity dates, and integrate bank interest seamlessly into your Net Worth.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            
            Button {
                onAddAccount()
            } label: {
                Label("Add Your First Bank Account", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(AppTheme.heroGradient)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .modifier(AppTheme.cardStyle())
    }
    
    private var heroCard: some View {
        let totalAssets = totalBankBalance + totalFDValue
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("TOTAL BANKING & FD ASSETS")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.8))
                    Text(totalAssets.formattedINR())
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                Spacer()
                Image(systemName: "building.columns.fill")
                    .font(.title)
                    .foregroundStyle(.white.opacity(0.85))
            }
            
            Divider()
                .background(Color.white.opacity(0.25))
            
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bank Balances (\(BankingPortfolioIntegration.activeBankAccounts(from: accounts).count))")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                    Text(totalBankBalance.formattedINR())
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Active FD Value (\(fixedDeposits.filter { $0.status.isOpen }.count))")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                    Text(totalFDValue.formattedINR())
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AppTheme.heroGradient)
        )
        .shadow(color: AppTheme.accent.opacity(0.25), radius: 8, x: 0, y: 4)
    }
    
    private var summaryCardsGrid: some View {
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            kpiCard(
                title: "Total Bank Balance",
                value: totalBankBalance.formattedINRCompact(),
                subtitle: totalBankBalance.formattedINR(),
                icon: "banknote.fill",
                color: AppTheme.accent
            )
            kpiCard(
                title: "Total FD Principal",
                value: totalFDPrincipal.formattedINRCompact(),
                subtitle: totalFDPrincipal.formattedINR(),
                icon: "lock.fill",
                color: AppTheme.accentSecondary
            )
            kpiCard(
                title: "Current FD Value",
                value: totalFDValue.formattedINRCompact(),
                subtitle: "Incl. accrued interest",
                icon: "chart.line.uptrend.xyaxis",
                color: AppTheme.profit
            )
            kpiCard(
                title: "Expected FD Interest",
                value: totalExpectedFDInterest.formattedINRCompact(),
                subtitle: "Projected at maturity",
                icon: "sparkles",
                color: .teal
            )
            kpiCard(
                title: "Interest (\(currentFY))",
                value: interestThisFY.formattedINRCompact(),
                subtitle: "Credited & realized",
                icon: "indianrupeesign.circle.fill",
                color: AppTheme.profit
            )
            kpiCard(
                title: "Lifetime Interest",
                value: interestLifetime.formattedINRCompact(),
                subtitle: "\(passiveIncomeEntries.filter(\.isValidBankPassiveIncome).count) entries",
                icon: "tray.full.fill",
                color: .indigo
            )
            Button {
                onNavigateSection(.calendar)
            } label: {
                kpiCard(
                    title: "Maturing in \(fdAlertWindowDays)d",
                    value: "\(maturingInWindow.count)",
                    subtitle: maturingInWindow.first.map { "Next: \($0.maturityDate.formatted(date: .abbreviated, time: .omitted))" } ?? "None upcoming",
                    icon: "calendar.badge.exclamationmark",
                    color: maturingInWindow.isEmpty ? .secondary : AppTheme.warning
                )
            }
            .buttonStyle(.plain)
            
            Button {
                onNavigateSection(.calendar)
            } label: {
                kpiCard(
                    title: "Awaiting Instructions",
                    value: "\(awaitingInstructions.count)",
                    subtitle: awaitingInstructions.isEmpty ? "All up to date" : "Action required",
                    icon: "exclamationmark.triangle.fill",
                    color: awaitingInstructions.isEmpty ? .secondary : AppTheme.loss
                )
            }
            .buttonStyle(.plain)
        }
    }
    
    private func kpiCard(title: String, value: String, subtitle: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundStyle(color)
            }
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(AppTheme.cardStyle())
    }
    
    private var quickActionsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                quickActionPill(title: "Add Account", icon: "plus.circle.fill", color: AppTheme.accent, action: onAddAccount)
                quickActionPill(title: "Create FD", icon: "lock.shield.fill", color: AppTheme.accentSecondary, action: onCreateFD)
                quickActionPill(title: "Transfer", icon: "arrow.left.arrow.right.circle.fill", color: .teal, action: onTransfer)
                quickActionPill(title: "Maturity Calendar", icon: "calendar", color: .orange) {
                    onNavigateSection(.calendar)
                }
                quickActionPill(title: "Interest Log", icon: "indianrupeesign.circle", color: AppTheme.profit) {
                    onNavigateSection(.interestIncome)
                }
            }
        }
    }
    
    private func quickActionPill(title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(AppTheme.subtleBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
    
    private var alertsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !awaitingInstructions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("\(awaitingInstructions.count) FD(s) Awaiting Maturity Instructions", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.loss)
                    
                    ForEach(awaitingInstructions.prefix(3)) { fd in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(fd.displayName)
                                    .font(.caption.weight(.semibold))
                                Text("Matured \(fd.maturityDate.formatted(date: .abbreviated, time: .omitted)) · \(fd.effectiveExpectedMaturityAmount.formattedINR())")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Decide") {
                                selectedFDForWorkflow = fd
                            }
                            .font(.caption.weight(.bold))
                            .buttonStyle(.borderedProminent)
                            .tint(AppTheme.loss)
                            .controlSize(.small)
                        }
                    }
                }
                .padding(12)
                .background(AppTheme.loss.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.loss.opacity(0.25), lineWidth: 1))
            }
            
            if !pendingPayouts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("\(pendingPayouts.count) Scheduled FD Interest Payout(s) Due", systemImage: "bell.badge.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.warning)
                    
                    ForEach(pendingPayouts.prefix(3), id: \.payout.id) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.fd.displayName)
                                    .font(.caption.weight(.semibold))
                                Text("Due \(item.payout.dueDate.formatted(date: .abbreviated, time: .omitted)) · \(item.payout.projectedGrossAmount.formattedINR())")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Credit") {
                                do {
                                    _ = try BankingService.recordFDInterestPayout(
                                        fd: item.fd,
                                        grossInterest: item.payout.projectedGrossAmount,
                                        creditDate: item.payout.dueDate,
                                        creditToBankAccount: true,
                                        schedulePeriodKey: item.payout.periodKey,
                                        isAutoGenerated: true,
                                        notes: "Scheduled \(item.fd.payoutFrequency.rawValue) payout",
                                        in: modelContext
                                    )
                                    payoutAlertMessage = "Credited \(item.payout.projectedGrossAmount.formattedINR()) to \(item.fd.bankAccount?.displayTitle ?? "bank account")."
                                } catch {
                                    payoutAlertMessage = error.localizedDescription
                                }
                            }
                            .font(.caption.weight(.bold))
                            .buttonStyle(.borderedProminent)
                            .tint(AppTheme.profit)
                            .controlSize(.small)
                        }
                    }
                }
                .padding(12)
                .background(AppTheme.warning.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.warning.opacity(0.25), lineWidth: 1))
            }
        }
    }
    
    // MARK: - 6 Banking Analytics Charts
    
    @ViewBuilder
    private var chartsSection: some View {
        VStack(spacing: 16) {
            // 1. Bank-wise Balance Distribution
            let bankBalData = bankWiseBalanceData
            if !bankBalData.isEmpty {
                chartCard(title: "Bank-wise Balance Distribution", subtitle: "Available liquidity across banks") {
                    Chart(bankBalData, id: \.bank) { item in
                        BarMark(
                            x: .value("Bank", item.bank),
                            y: .value("Balance", item.amount)
                        )
                        .foregroundStyle(AppTheme.accent)
                        .cornerRadius(6)
                    }
                    .chartYAxis {
                        AxisMarks { val in
                            AxisGridLine()
                            if let d = val.as(Double.self) {
                                AxisValueLabel { Text(d.formattedCompactChart(currencyCode: "INR")).font(.caption2) }
                            }
                        }
                    }
                    .frame(height: 190)
                }
            }
            
            // 2. Bank-wise FD Distribution
            let bankFDData = bankWiseFDData
            if !bankFDData.isEmpty {
                chartCard(title: "Bank-wise Fixed Deposit Distribution", subtitle: "Current FD valuation per bank") {
                    Chart(bankFDData, id: \.bank) { item in
                        BarMark(
                            x: .value("Bank", item.bank),
                            y: .value("FD Value", item.amount)
                        )
                        .foregroundStyle(AppTheme.accentSecondary)
                        .cornerRadius(6)
                    }
                    .chartYAxis {
                        AxisMarks { val in
                            AxisGridLine()
                            if let d = val.as(Double.self) {
                                AxisValueLabel { Text(d.formattedCompactChart(currencyCode: "INR")).font(.caption2) }
                            }
                        }
                    }
                    .frame(height: 190)
                }
            }
            
            // 3. Monthly Interest Income (Current Indian FY Apr-Mar)
            let monthlyInt = monthlyInterestFYData
            if monthlyInt.contains(where: { $0.amount > 0 }) {
                chartCard(title: "Monthly Interest Income (\(currentFY))", subtitle: "Savings & FD interest credited Apr–Mar") {
                    Chart(monthlyInt, id: \.label) { item in
                        BarMark(
                            x: .value("Month", item.label),
                            y: .value("Interest", item.amount)
                        )
                        .foregroundStyle(AppTheme.profit)
                        .cornerRadius(4)
                    }
                    .chartYAxis {
                        AxisMarks { val in
                            AxisGridLine()
                            if let d = val.as(Double.self) {
                                AxisValueLabel { Text(d.formattedCompactChart(currencyCode: "INR")).font(.caption2) }
                            }
                        }
                    }
                    .frame(height: 190)
                }
            }
            
            // 4. Financial-Year-wise Interest Income
            let fyData = fyWiseInterestData
            if !fyData.isEmpty {
                chartCard(title: "Financial-Year-wise Interest Income", subtitle: "Indian FY (April–March) gross interest") {
                    Chart(fyData, id: \.fy) { item in
                        BarMark(
                            x: .value("FY", item.fy),
                            y: .value("Interest", item.amount)
                        )
                        .foregroundStyle(Color.teal)
                        .cornerRadius(6)
                    }
                    .chartYAxis {
                        AxisMarks { val in
                            AxisGridLine()
                            if let d = val.as(Double.self) {
                                AxisValueLabel { Text(d.formattedCompactChart(currencyCode: "INR")).font(.caption2) }
                            }
                        }
                    }
                    .frame(height: 190)
                }
            }
            
            // 5. Upcoming FD Maturity Timeline
            let maturityTimeline = upcomingMaturityTimelineData
            if !maturityTimeline.isEmpty {
                chartCard(title: "Upcoming FD Maturity Timeline", subtitle: "Expected maturity inflow by month") {
                    Chart(maturityTimeline, id: \.label) { item in
                        BarMark(
                            x: .value("Month", item.label),
                            y: .value("Maturity Value", item.amount)
                        )
                        .foregroundStyle(AppTheme.warning)
                        .cornerRadius(6)
                    }
                    .chartYAxis {
                        AxisMarks { val in
                            AxisGridLine()
                            if let d = val.as(Double.self) {
                                AxisValueLabel { Text(d.formattedCompactChart(currencyCode: "INR")).font(.caption2) }
                            }
                        }
                    }
                    .frame(height: 190)
                }
            }
            
            // 6. Savings Account vs FD Allocation
            if totalBankBalance > 0 || totalFDValue > 0 {
                AllocationChartOrTableCard(
                    title: "Savings & Bank Balances vs Fixed Deposits",
                    subtitle: "Liquid cash vs term deposits",
                    slices: [
                        PieSlice(label: "Bank Account Balances", value: totalBankBalance.doubleValue),
                        PieSlice(label: "Fixed Deposits", value: totalFDValue.doubleValue)
                    ].filter { $0.value > 0 },
                    currencyCode: "INR"
                )
            }
        }
    }
    
    private func chartCard<Content: View>(title: String, subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            content()
        }
        .modifier(AppTheme.cardStyle())
    }
    
    // MARK: - Chart Data Computations
    
    private var bankWiseBalanceData: [(bank: String, amount: Double)] {
        var map: [String: Decimal] = [:]
        for acc in BankingPortfolioIntegration.activeBankAccounts(from: accounts) {
            map[acc.bankName, default: Decimal.zero] += acc.currentBalance
        }
        return map.map { ($0.key, $0.value.doubleValue) }
            .filter { $0.amount > 0 }
            .sorted { $0.amount > $1.amount }
    }
    
    private var bankWiseFDData: [(bank: String, amount: Double)] {
        var map: [String: Decimal] = [:]
        for fd in fixedDeposits where fd.status.isOpen {
            let bank = fd.bankAccount?.bankName ?? "Other"
            map[bank, default: Decimal.zero] += fd.currentValuation()
        }
        return map.map { ($0.key, $0.value.doubleValue) }
            .filter { $0.amount > 0 }
            .sorted { $0.amount > $1.amount }
    }
    
    private var monthlyInterestFYData: [(label: String, amount: Double)] {
        let cal = Calendar.current
        let startYear = BankingCalculator.indianFYStartYear(for: Date())
        let monthsOrder = [4, 5, 6, 7, 8, 9, 10, 11, 12, 1, 2, 3]
        let formatter = DateFormatter()
        return monthsOrder.map { m in
            let yr = m >= 4 ? startYear : (startYear + 1)
            let total = passiveIncomeEntries
                .filter { entry in
                    entry.isValidBankPassiveIncome &&
                    cal.component(.year, from: entry.creditDate) == yr &&
                    cal.component(.month, from: entry.creditDate) == m
                }
                .reduce(Decimal.zero) { $0 + $1.grossAmount }
            return (label: formatter.shortMonthSymbols[m - 1], amount: total.doubleValue)
        }
    }
    
    private var fyWiseInterestData: [(fy: String, amount: Double)] {
        var map: [String: Decimal] = [:]
        for entry in passiveIncomeEntries where entry.isValidBankPassiveIncome {
            map[entry.financialYear, default: Decimal.zero] += entry.grossAmount
        }
        return map.map { ($0.key, $0.value.doubleValue) }.sorted { $0.fy < $1.fy }
    }
    
    private var upcomingMaturityTimelineData: [(label: String, amount: Double)] {
        let openFDs = fixedDeposits.filter { $0.status.isOpen }.sorted { $0.maturityDate < $1.maturityDate }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM yy"
        var orderedKeys: [String] = []
        var totals: [String: Decimal] = [:]
        for fd in openFDs {
            let key = formatter.string(from: fd.maturityDate)
            if totals[key] == nil {
                orderedKeys.append(key)
            }
            totals[key, default: Decimal.zero] += fd.effectiveExpectedMaturityAmount
        }
        return orderedKeys.prefix(12).map { ($0, (totals[$0] ?? Decimal.zero).doubleValue) }
    }
}
