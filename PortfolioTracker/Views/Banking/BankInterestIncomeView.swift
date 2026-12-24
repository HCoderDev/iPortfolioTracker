//
//  BankInterestIncomeView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct BankInterestIncomeView: View {
    @Environment(\.modelContext) private var modelContext
    let accounts: [BankAccount]
    let fixedDeposits: [FixedDeposit]
    let passiveIncomeEntries: [PassiveIncomeEntry]
    
    @State private var selectedFY: String = "All FYs"
    @State private var selectedTypeFilter: String = "All Types"
    @State private var showManualEntrySheet = false
    @State private var alertMessage: String?
    
    private var availableFYs: [String] {
        let fys = Set(passiveIncomeEntries.map { $0.financialYear })
        return ["All FYs"] + fys.sorted(by: >)
    }
    
    private var filteredEntries: [PassiveIncomeEntry] {
        passiveIncomeEntries.filter { entry in
            guard entry.isValidBankPassiveIncome else { return false }
            if selectedFY != "All FYs" && entry.financialYear != selectedFY { return false }
            if selectedTypeFilter == "Savings Interest" && entry.incomeType.categoryBucket != "Bank Savings Interest" { return false }
            if selectedTypeFilter == "FD Interest" && entry.incomeType.categoryBucket != "FD Interest" { return false }
            return true
        }.sorted { $0.creditDate > $1.creditDate }
    }
    
    private var pendingPayouts: [(fd: FixedDeposit, payout: FDScheduledPayout)] {
        BankingPortfolioIntegration.pendingScheduledPayouts(from: fixedDeposits)
    }
    
    private var totalGross: Decimal {
        filteredEntries.reduce(Decimal.zero) { $0 + $1.grossAmount }
    }
    
    private var totalTDS: Decimal {
        filteredEntries.reduce(Decimal.zero) { $0 + $1.tdsAmount }
    }
    
    private var totalNet: Decimal {
        filteredEntries.reduce(Decimal.zero) { $0 + $1.netAmount }
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Summary Card
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("BANK INTEREST INCOME")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(AppTheme.accent)
                            Text(totalGross.formattedINR())
                                .font(.system(size: 26, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AppTheme.profit)
                        }
                        Spacer()
                        Button {
                            showManualEntrySheet = true
                        } label: {
                            Label("Add Interest", systemImage: "plus.circle.fill")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(AppTheme.profitGradient)
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(accounts.isEmpty)
                    }
                    
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TDS Deducted")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(totalTDS.formattedINR())
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.warning)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Net Credited")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(totalNet.formattedINR())
                                .font(.subheadline.weight(.bold))
                        }
                    }
                    
                    Divider()
                    
                    HStack {
                        Picker("Financial Year", selection: $selectedFY) {
                            ForEach(availableFYs, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.menu)
                        
                        Spacer()
                        
                        Picker("Income Type", selection: $selectedTypeFilter) {
                            Text("All Types").tag("All Types")
                            Text("Savings Interest").tag("Savings Interest")
                            Text("FD Interest").tag("FD Interest")
                        }
                        .pickerStyle(.menu)
                    }
                }
                .modifier(AppTheme.cardStyle())
                
                // Pending Scheduled FD Payouts
                if !pendingPayouts.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Due FD Payouts (\(pendingPayouts.count))", systemImage: "clock.badge.exclamationmark")
                            .font(.headline)
                            .foregroundStyle(AppTheme.warning)
                        Divider()
                        ForEach(pendingPayouts, id: \.payout.id) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.fd.displayName)
                                        .font(.subheadline.weight(.semibold))
                                    Text("\(item.fd.bankAccount?.displayTitle ?? "Bank") · Due \(item.payout.dueDate.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text(item.payout.projectedGrossAmount.formattedINR())
                                        .font(.caption.weight(.bold))
                                    Button("Credit") {
                                        creditPayout(item)
                                    }
                                    .font(.caption2.weight(.bold))
                                    .buttonStyle(.borderedProminent)
                                    .tint(AppTheme.profit)
                                    .controlSize(.mini)
                                }
                            }
                            Divider()
                        }
                    }
                    .modifier(AppTheme.cardStyle())
                }
                
                // Entries List
                if filteredEntries.isEmpty {
                    ContentUnavailableView(
                        "No Bank Interest Entries",
                        systemImage: "indianrupeesign.circle",
                        description: Text("Savings account interest and FD interest credits appear here and feed directly into Passive Income.")
                    )
                    .padding(.top, 30)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Interest Credits (\(filteredEntries.count))")
                            .font(.headline)
                        Divider()
                        ForEach(filteredEntries) { entry in
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.linkedFDNameSnapshot ?? entry.bankAccount?.displayTitle ?? entry.bankName)
                                        .font(.subheadline.weight(.semibold))
                                    HStack(spacing: 6) {
                                        Text(entry.incomeType.rawValue)
                                        Text("·")
                                        Text(entry.creditDate.formatted(date: .abbreviated, time: .omitted))
                                        Text("·")
                                        Text(entry.financialYear)
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    if let notes = entry.notes, !notes.isEmpty {
                                        Text(notes)
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("+\(entry.grossAmount.formattedINR())")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(AppTheme.profit)
                                    if entry.tdsAmount > 0 {
                                        Text("TDS: \(entry.tdsAmount.formattedINR()) · Net: \(entry.netAmount.formattedINR())")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.vertical, 3)
                            Divider()
                        }
                    }
                    .modifier(AppTheme.cardStyle())
                }
            }
            .padding(16)
        }
        .sheet(isPresented: $showManualEntrySheet) {
            ManualBankInterestSheet(accounts: accounts, fixedDeposits: fixedDeposits)
        }
        .alert("Interest Credit", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK") { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }
    
    private func creditPayout(_ item: (fd: FixedDeposit, payout: FDScheduledPayout)) {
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
            alertMessage = "Credited \(item.payout.projectedGrossAmount.formattedINR()) to \(item.fd.bankAccount?.displayTitle ?? "account")."
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}

struct ManualBankInterestSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let accounts: [BankAccount]
    let fixedDeposits: [FixedDeposit]
    
    @State private var selectedAccount: BankAccount?
    @State private var selectedFD: FixedDeposit?
    @State private var incomeType: BankIncomeType = .savingsInterest
    @State private var grossStr = ""
    @State private var tdsStr = ""
    @State private var creditDate = Date()
    @State private var notes = ""
    @State private var errorMessage: String?
    
    private var accountFDs: [FixedDeposit] {
        guard let acc = selectedAccount else { return [] }
        return fixedDeposits.filter { $0.bankAccount?.id == acc.id }
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Account & Source") {
                    Picker("Bank Account", selection: $selectedAccount) {
                        ForEach(accounts.filter { $0.status != .archived }) { acc in
                            Text(acc.displayTitle).tag(acc as BankAccount?)
                        }
                    }
                    
                    Picker("Income Type", selection: $incomeType) {
                        ForEach(BankIncomeType.allCases) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    
                    if incomeType.categoryBucket == "FD Interest" && !accountFDs.isEmpty {
                        Picker("Linked FD (Optional)", selection: $selectedFD) {
                            Text("None / General FD").tag(nil as FixedDeposit?)
                            ForEach(accountFDs) { fd in
                                Text(fd.displayName).tag(fd as FixedDeposit?)
                            }
                        }
                    }
                }
                
                Section("Interest & TDS") {
                    TextField("Gross Interest Amount (₹)", text: $grossStr)
                        .keyboardType(.decimalPad)
                    TextField("TDS Deducted (Optional, ₹)", text: $tdsStr)
                        .keyboardType(.decimalPad)
                    DatePicker("Credit Date", selection: $creditDate, displayedComponents: .date)
                    Text("Financial Year: \(BankingCalculator.indianFinancialYear(for: creditDate))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Notes (Optional)", text: $notes)
                }
            }
            .navigationTitle("Log Bank Interest")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .bold()
                        .disabled(selectedAccount == nil || (Decimal(string: grossStr) ?? 0) <= 0)
                }
            }
            .onAppear {
                if selectedAccount == nil {
                    selectedAccount = accounts.first(where: { $0.status != .archived })
                }
            }
            .alert("Error", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
    
    private func save() {
        guard let acc = selectedAccount,
              let gross = Decimal(string: grossStr.trimmingCharacters(in: .whitespaces)),
              gross > 0 else { return }
        let tds = Decimal(string: tdsStr.trimmingCharacters(in: .whitespaces)) ?? Decimal.zero
        do {
            if let fd = selectedFD, incomeType.categoryBucket == "FD Interest" {
                _ = try BankingService.recordFDInterestPayout(
                    fd: fd,
                    grossInterest: gross,
                    tdsAmount: tds,
                    creditDate: creditDate,
                    creditToBankAccount: true,
                    schedulePeriodKey: nil,
                    isAutoGenerated: false,
                    notes: notes.isEmpty ? nil : notes,
                    in: modelContext
                )
            } else {
                _ = try BankingService.recordSavingsInterest(
                    account: acc,
                    grossInterest: gross,
                    tdsAmount: tds,
                    creditDate: creditDate,
                    incomeType: incomeType,
                    notes: notes.isEmpty ? nil : notes,
                    in: modelContext
                )
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
