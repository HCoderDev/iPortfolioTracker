//
//  FixedDepositsListView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct FixedDepositsListView: View {
    let accounts: [BankAccount]
    let fixedDeposits: [FixedDeposit]
    
    enum FDFilterMode: String, CaseIterable, Identifiable {
        case active = "Active"
        case awaiting = "Awaiting Action"
        case closed = "Closed / Renewed"
        case all = "All"
        var id: String { rawValue }
    }
    
    @State private var filterMode: FDFilterMode = .active
    @State private var selectedBankFilter: String = "All Banks"
    @State private var searchText = ""
    @State private var showCreateFD = false
    
    private var bankNames: [String] {
        let names = Set(fixedDeposits.compactMap { $0.bankAccount?.bankName })
        return ["All Banks"] + names.sorted()
    }
    
    private var filteredFDs: [FixedDeposit] {
        let base = fixedDeposits.filter { fd in
            switch filterMode {
            case .active:
                return fd.status == .active
            case .awaiting:
                return fd.urgencyStatus() == .actionRequired
            case .closed:
                return !fd.status.isOpen
            case .all:
                return true
            }
        }
        let bankFiltered = base.filter { fd in
            selectedBankFilter == "All Banks" || fd.bankAccount?.bankName == selectedBankFilter
        }
        if searchText.isEmpty {
            return bankFiltered.sorted { $0.maturityDate < $1.maturityDate }
        }
        let q = searchText.lowercased()
        return bankFiltered.filter {
            $0.displayName.lowercased().contains(q) ||
            ($0.bankAccount?.bankName.lowercased().contains(q) ?? false) ||
            ($0.fdNumber?.lowercased().contains(q) ?? false)
        }.sorted { $0.maturityDate < $1.maturityDate }
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                // Filter Controls
                VStack(spacing: 10) {
                    Picker("Filter", selection: $filterMode) {
                        ForEach(FDFilterMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    
                    HStack(spacing: 10) {
                        HStack {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.secondary)
                            TextField("Search FD or bank...", text: $searchText)
                                .textFieldStyle(.plain)
                                .font(.subheadline)
                        }
                        .padding(8)
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        
                        Picker("Bank", selection: $selectedBankFilter) {
                            ForEach(bankNames, id: \.self) { name in
                                Text(name).tag(name)
                            }
                        }
                        .pickerStyle(.menu)
                        
                        Button {
                            showCreateFD = true
                        } label: {
                            Label("New FD", systemImage: "plus")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(AppTheme.accentSecondary)
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(BankingPortfolioIntegration.activeBankAccounts(from: accounts).isEmpty)
                    }
                }
                
                if filteredFDs.isEmpty {
                    ContentUnavailableView(
                        "No Fixed Deposits",
                        systemImage: "lock.shield",
                        description: Text(accounts.isEmpty ? "Add a bank account first, then create Fixed Deposits under it." : "No Fixed Deposits match your current filter.")
                    )
                    .padding(.top, 30)
                } else {
                    ForEach(filteredFDs) { fd in
                        NavigationLink(destination: FixedDepositDetailView(fixedDeposit: fd)) {
                            FDListCardView(fd: fd)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
        .sheet(isPresented: $showCreateFD) {
            CreateFixedDepositSheet(preselectedAccount: BankingPortfolioIntegration.activeBankAccounts(from: accounts).first)
        }
    }
}

struct FDListCardView: View {
    let fd: FixedDeposit
    
    var body: some View {
        let urgency = fd.urgencyStatus()
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(fd.bankAccount?.displayTitle ?? "Bank Account")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                    Text(fd.displayName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    HStack(spacing: 6) {
                        Text(fd.depositKind.shortLabel)
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background((fd.isRecurringDeposit ? Color.teal : AppTheme.accentSecondary).opacity(0.15))
                            .foregroundStyle(fd.isRecurringDeposit ? .teal : AppTheme.accentSecondary)
                            .clipShape(Capsule())
                        if let num = fd.fdNumber, !num.isEmpty {
                            Text("#\(num)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if fd.isRecurringDeposit, let inst = fd.monthlyInstallment {
                            Text("₹\(inst.doubleValue.formattedCompact)/mo")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(fd.status.isOpen ? urgency.rawValue : fd.status.rawValue)
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background((fd.status.isOpen ? urgency.color : fd.status.color).opacity(0.14))
                        .foregroundStyle(fd.status.isOpen ? urgency.color : fd.status.color)
                        .clipShape(Capsule())
                    
                    Text("\(fd.interestRate.doubleValue.formatted2)% p.a. · \(fd.interestType.rawValue)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            
            if fd.status.isOpen {
                ProgressView(value: fd.tenureProgress)
                    .tint(urgency.color)
                
                HStack {
                    Text("Elapsed: \(fd.elapsedDays())d / \(fd.totalTenureDays)d")
                    Spacer()
                    Text(fd.remainingDays() == 0 ? "Matured" : "\(fd.remainingDays()) days left")
                        .fontWeight(.bold)
                        .foregroundStyle(urgency.color)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            
            Divider()
            
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Principal")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(fd.principalAmount.formattedINR())
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                Spacer()
                VStack(alignment: .center, spacing: 2) {
                    Text(fd.status.isOpen ? "Current Value" : "Actual Maturity")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    let displayVal = fd.status.isOpen ? fd.currentValuation() : (fd.actualMaturityAmount ?? fd.principalAmount)
                    Text(displayVal.formattedINR())
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.accent)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Maturity Date")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(fd.maturityDate.formatted(date: .abbreviated, time: .omitted))
                        .font(.subheadline.weight(.semibold))
                }
            }
        }
        .modifier(AppTheme.cardStyle())
    }
}

// MARK: - Create Fixed Deposit Sheet

struct CreateFixedDepositSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \BankAccount.nickname) private var allAccounts: [BankAccount]
    
    let preselectedAccount: BankAccount?
    var initialDepositKind: DepositKind = .fixedDeposit
    
    @State private var selectedAccount: BankAccount?
    @State private var depositKind: DepositKind = .fixedDeposit
    @State private var fdName = ""
    @State private var fdNumber = ""
    @State private var principalStr = ""
    @State private var monthlyInstallmentStr = ""
    @State private var installmentsPaidCount = 1
    @State private var bookingDate = Date()
    @State private var tenureYears = 1
    @State private var tenureMonths = 0
    @State private var tenureDays = 0
    @State private var customMaturityDate = false
    @State private var manualMaturityDate = Date()
    @State private var interestRateStr = "7.00"
    @State private var interestType: FDInterestType = .cumulative
    @State private var compoundingFrequency: InterestFrequency = .quarterly
    @State private var payoutFrequency: FDPayoutFrequency = .atMaturity
    @State private var convention: FDCalculationConvention = .indianQuarterly
    @State private var bankConfirmedMaturityStr = ""
    @State private var nominee = ""
    @State private var notes = ""
    @State private var deductFromBankBalance = true
    @State private var userToggledDeduct = false
    @State private var errorMessage: String?

    private var activeAccounts: [BankAccount] {
        allAccounts.filter { $0.status != .archived }
    }

    private var matchingExistingBankDebits: [BankTransaction] {
        guard let account = selectedAccount else { return [] }
        let targetAmount = (depositKind == .recurringDeposit) ? parsedMonthlyInstallment : parsedPrincipal
        return BankingService.matchingUnlinkedFDCreationDebits(
            forAccount: account,
            amount: targetAmount,
            aroundDate: bookingDate
        )
    }
    
    private var resolvedMaturityDate: Date {
        if customMaturityDate {
            return manualMaturityDate
        }
        return BankingCalculator.calculateMaturityDate(
            bookingDate: bookingDate,
            years: tenureYears,
            months: tenureMonths,
            days: tenureDays
        )
    }
    
    private var parsedPrincipal: Decimal {
        if depositKind == .recurringDeposit {
            return parsedMonthlyInstallment * Decimal(max(1, installmentsPaidCount))
        }
        return Decimal(string: principalStr.trimmingCharacters(in: .whitespaces)) ?? Decimal.zero
    }
    
    private var parsedMonthlyInstallment: Decimal {
        Decimal(string: monthlyInstallmentStr.trimmingCharacters(in: .whitespaces)) ?? Decimal.zero
    }
    
    private var totalRDMonths: Int {
        max(1, (tenureYears * 12) + tenureMonths)
    }
    
    private var parsedRate: Decimal {
        Decimal(string: interestRateStr.trimmingCharacters(in: .whitespaces)) ?? Decimal.zero
    }
    
    private var projectedMaturity: Decimal {
        if depositKind == .recurringDeposit {
            guard parsedMonthlyInstallment > 0 else { return Decimal.zero }
            return BankingCalculator.calculateRDMaturity(
                monthlyInstallment: parsedMonthlyInstallment,
                annualRatePercent: parsedRate,
                totalMonths: totalRDMonths,
                compounding: compoundingFrequency
            )
        }
        guard parsedPrincipal > 0 else { return Decimal.zero }
        if interestType == .cumulative {
            return BankingCalculator.calculateCumulativeMaturity(
                principal: parsedPrincipal,
                annualRatePercent: parsedRate,
                bookingDate: bookingDate,
                maturityDate: resolvedMaturityDate,
                compounding: compoundingFrequency,
                convention: convention
            )
        } else {
            return parsedPrincipal
        }
    }
    
    private var projectedTotalInterest: Decimal {
        if depositKind == .recurringDeposit {
            let totalInvested = parsedMonthlyInstallment * Decimal(totalRDMonths)
            return max(Decimal.zero, projectedMaturity - totalInvested)
        }
        guard parsedPrincipal > 0 else { return Decimal.zero }
        if interestType == .cumulative {
            return max(Decimal.zero, projectedMaturity - parsedPrincipal)
        } else {
            return BankingCalculator.projectedNonCumulativeTotalInterest(
                principal: parsedPrincipal,
                annualRatePercent: parsedRate,
                bookingDate: bookingDate,
                maturityDate: resolvedMaturityDate,
                convention: convention
            )
        }
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Bank Account & Identity") {
                    Picker("Deposit Type", selection: $depositKind) {
                        ForEach(DepositKind.allCases) { kind in
                            Text(kind.rawValue).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    
                    Picker("Bank Account", selection: $selectedAccount) {
                        Text("Select Account...").tag(nil as BankAccount?)
                        ForEach(activeAccounts) { acc in
                            Text("\(acc.displayTitle) (\(acc.currentBalance.formattedINR()))").tag(acc as BankAccount?)
                        }
                    }
                    
                    TextField(depositKind == .recurringDeposit ? "RD Name (Optional, e.g., SBI 2-Yr RD)" : "FD Name (Optional, e.g., SBI 1-Yr FD)", text: $fdName)
                    TextField(depositKind == .recurringDeposit ? "RD Account / Receipt # (Optional)" : "FD Receipt / Account # (Optional)", text: $fdNumber)
                }
                
                Section("Deposit & Tenure") {
                    if depositKind == .recurringDeposit {
                        TextField("Monthly Installment (₹)", text: $monthlyInstallmentStr)
                            .keyboardType(.decimalPad)
                        Stepper("Installments Paid So Far: \(installmentsPaidCount)", value: $installmentsPaidCount, in: 1...max(1, totalRDMonths))
                        LabeledContent("Deposited Principal So Far", value: parsedPrincipal.formattedINR())
                    } else {
                        TextField("Principal Amount (₹)", text: $principalStr)
                            .keyboardType(.decimalPad)
                    }
                    
                    DatePicker("Booking Date", selection: $bookingDate, displayedComponents: .date)
                    
                    HStack {
                        Stepper("Years: \(tenureYears)", value: $tenureYears, in: 0...30)
                    }
                    HStack {
                        Stepper("Months: \(tenureMonths)", value: $tenureMonths, in: 0...11)
                    }
                    HStack {
                        Stepper("Days: \(tenureDays)", value: $tenureDays, in: 0...364)
                    }
                    
                    Toggle("Override Maturity Date Manually", isOn: $customMaturityDate)
                    if customMaturityDate {
                        DatePicker("Maturity Date", selection: $manualMaturityDate, displayedComponents: .date)
                    } else {
                        LabeledContent("Calculated Maturity Date", value: resolvedMaturityDate.formatted(date: .abbreviated, time: .omitted))
                    }
                    
                    let totalDays = max(0, BankingCalculator.daysBetween(bookingDate, resolvedMaturityDate))
                    LabeledContent("Total Tenure", value: "\(totalDays) days")
                }
                
                Section("Interest & Compounding") {
                    TextField("Annual Interest Rate (% p.a.)", text: $interestRateStr)
                        .keyboardType(.decimalPad)
                    
                    if depositKind == .fixedDeposit {
                        Picker("Interest Type", selection: $interestType) {
                            ForEach(FDInterestType.allCases) { t in
                                Text(t.rawValue).tag(t)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    
                    if depositKind == .recurringDeposit || interestType == .cumulative {
                        Picker("Compounding Frequency", selection: $compoundingFrequency) {
                            ForEach(InterestFrequency.allCases) { f in
                                Text(f.rawValue).tag(f)
                            }
                        }
                    } else {
                        Picker("Payout Frequency", selection: $payoutFrequency) {
                            ForEach(FDPayoutFrequency.allCases.filter { $0 != .atMaturity }) { f in
                                Text(f.rawValue).tag(f)
                            }
                        }
                    }
                    
                    Picker("Interest Convention", selection: $convention) {
                        ForEach(FDCalculationConvention.allCases) { c in
                            Text(c.rawValue).tag(c)
                        }
                    }
                }
                
                Section("Projected Maturity & Bank Reconciliation") {
                    LabeledContent("Projected Total Interest", value: projectedTotalInterest.formattedINR())
                    LabeledContent("Projected Maturity Value", value: (interestType == .cumulative ? projectedMaturity : (parsedPrincipal + projectedTotalInterest)).formattedINR())
                    
                    TextField("Bank-Confirmed Maturity Amount (Optional, ₹)", text: $bankConfirmedMaturityStr)
                        .keyboardType(.decimalPad)
                    
                    Toggle(
                        depositKind == .recurringDeposit ? "Debit 1st Installment from Linked Bank Balance" : "Debit Principal from Linked Bank Balance",
                        isOn: Binding(
                            get: { deductFromBankBalance },
                            set: { newValue in
                                userToggledDeduct = true
                                deductFromBankBalance = newValue
                            }
                        )
                    )
                    .tint(AppTheme.accent)

                    if let existingMatch = matchingExistingBankDebits.first {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: deductFromBankBalance ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .foregroundStyle(deductFromBankBalance ? AppTheme.warning : AppTheme.profit)
                                .font(.caption)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(deductFromBankBalance
                                     ? "Possible Double Deduction Detected"
                                     : "Already Recorded in Bank Statement")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(deductFromBankBalance ? AppTheme.warning : AppTheme.profit)
                                Text("Matched \(existingMatch.transactionDate.formatted(date: .abbreviated, time: .omitted)) · \(existingMatch.txDescription) (\(existingMatch.amount.formattedINR())). \(deductFromBankBalance ? "Keeping this toggle ON will deduct \(existingMatch.amount.formattedINR()) a second time." : "Bank balance deduction is turned OFF so the balance is not deducted twice.")")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(8)
                        .background((deductFromBankBalance ? AppTheme.warning : AppTheme.profit).opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                
                Section("Nominee & Notes") {
                    TextField("Nominee (Optional)", text: $nominee)
                    TextField("Notes (Optional)", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .navigationTitle(depositKind == .recurringDeposit ? "Create Recurring Deposit" : "Create Fixed Deposit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(depositKind == .recurringDeposit ? "Create RD" : "Create FD") {
                        createFD()
                    }
                    .bold()
                    .disabled(selectedAccount == nil || (depositKind == .recurringDeposit ? parsedMonthlyInstallment <= 0 : parsedPrincipal <= 0))
                }
            }
            .onAppear {
                depositKind = initialDepositKind
                if selectedAccount == nil {
                    selectedAccount = preselectedAccount ?? activeAccounts.first
                }
                manualMaturityDate = resolvedMaturityDate
                if !userToggledDeduct && !matchingExistingBankDebits.isEmpty {
                    deductFromBankBalance = false
                }
            }
            .onChange(of: selectedAccount?.id) { _, _ in
                if !userToggledDeduct {
                    deductFromBankBalance = matchingExistingBankDebits.isEmpty
                }
            }
            .onChange(of: principalStr) { _, _ in
                if !userToggledDeduct {
                    deductFromBankBalance = matchingExistingBankDebits.isEmpty
                }
            }
            .onChange(of: monthlyInstallmentStr) { _, _ in
                if !userToggledDeduct {
                    deductFromBankBalance = matchingExistingBankDebits.isEmpty
                }
            }
            .onChange(of: bookingDate) { _, _ in
                if !userToggledDeduct {
                    deductFromBankBalance = matchingExistingBankDebits.isEmpty
                }
            }
            .onChange(of: interestType) { _, newType in
                if newType == .cumulative {
                    payoutFrequency = .atMaturity
                } else if payoutFrequency == .atMaturity {
                    payoutFrequency = .quarterly
                }
            }
            .alert("Creation Error", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
    
    private func createFD() {
        guard let account = selectedAccount else { return }
        let confirmedOverride = Decimal(string: bankConfirmedMaturityStr.trimmingCharacters(in: .whitespaces))
        do {
            _ = try BankingService.createFixedDeposit(
                bankAccount: account,
                fdName: fdName,
                fdNumber: fdNumber.isEmpty ? nil : fdNumber,
                depositKind: depositKind,
                monthlyInstallment: depositKind == .recurringDeposit ? parsedMonthlyInstallment : nil,
                totalInstallmentsCount: depositKind == .recurringDeposit ? totalRDMonths : nil,
                installmentsPaidCount: depositKind == .recurringDeposit ? installmentsPaidCount : nil,
                principalAmount: parsedPrincipal,
                bookingDate: bookingDate,
                tenureYears: tenureYears,
                tenureMonths: tenureMonths,
                tenureDays: tenureDays,
                maturityDateOverride: customMaturityDate ? manualMaturityDate : nil,
                interestRate: parsedRate,
                interestType: depositKind == .recurringDeposit ? .cumulative : interestType,
                compoundingFrequency: compoundingFrequency,
                payoutFrequency: (depositKind == .recurringDeposit || interestType == .cumulative) ? .atMaturity : payoutFrequency,
                calculationConvention: convention,
                bankConfirmedMaturityAmount: confirmedOverride,
                nominee: nominee.isEmpty ? nil : nominee,
                notes: notes.isEmpty ? nil : notes,
                deductFromBankBalance: deductFromBankBalance,
                in: modelContext
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
