//
//  FixedDepositDetailView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct FixedDepositDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \FixedDeposit.bookingDate) private var allFDs: [FixedDeposit]
    
    let fixedDeposit: FixedDeposit
    
    @State private var showMaturitySheet = false
    @State private var startPrematureClosure = false
    @State private var showEditConfirmedMaturity = false
    @State private var confirmedMaturityInput = ""
    @State private var showManualPayoutSheet = false
    @State private var showRemoveDuplicateDebitConfirm = false
    @State private var alertMessage: String?

    private var linkedFDCreationTransactions: [BankTransaction] {
        guard let account = fixedDeposit.bankAccount else { return [] }
        let targetID = fixedDeposit.id
        let key = "fd-create-\(targetID.uuidString)"
        return account.transactions.filter {
            $0.transactionType == .fdCreation &&
            ($0.linkedFDId == targetID || $0.idempotencyKey == key)
        }
    }

    private var matchingStatementDebits: [BankTransaction] {
        guard let account = fixedDeposit.bankAccount else { return [] }
        return BankingService.matchingUnlinkedFDCreationDebits(
            forAccount: account,
            amount: fixedDeposit.principalAmount,
            aroundDate: fixedDeposit.bookingDate
        )
    }
    
    private var renewalChain: [FixedDeposit] {
        BankingService.renewalChain(for: fixedDeposit, in: allFDs)
    }
    
    private var payoutSchedule: [FDScheduledPayout] {
        BankingCalculator.periodicPayoutSchedule(for: fixedDeposit)
    }
    
    var body: some View {
        let totalDays = fixedDeposit.totalTenureDays
        let elapsed = fixedDeposit.elapsedDays()
        let remaining = fixedDeposit.remainingDays()
        let urgency = fixedDeposit.urgencyStatus()
        
        ScrollView {
            VStack(spacing: 18) {
                // Hero Card with Maturity Countdown & Progress Bar
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(fixedDeposit.bankAccount?.displayTitle ?? "Bank Account")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white.opacity(0.85))
                            Text(fixedDeposit.displayName)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.white)
                            if let num = fixedDeposit.fdNumber, !num.isEmpty {
                                Text("Receipt / FD #: \(num)")
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                        }
                        Spacer()
                        Text(fixedDeposit.status.rawValue)
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.2))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fixedDeposit.status.isOpen ? "CURRENT VALUATION" : "ACTUAL MATURITY")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.75))
                            let heroAmount = fixedDeposit.status.isOpen
                                ? fixedDeposit.currentValuation()
                                : (fixedDeposit.actualMaturityAmount ?? fixedDeposit.principalAmount)
                            Text(heroAmount.formattedINR())
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                        }
                        Spacer()
                        if fixedDeposit.status.isOpen {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("MATURITY COUNTDOWN")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.75))
                                Text(remaining == 0 ? "MATURED" : "\(remaining) Days")
                                    .font(.title3.weight(.black))
                                    .foregroundStyle(remaining <= 7 ? Color.yellow : .white)
                            }
                        }
                    }
                    
                    // Visual Progress Bar
                    VStack(alignment: .leading, spacing: 6) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.white.opacity(0.2))
                                    .frame(height: 10)
                                Capsule()
                                    .fill(Color.white)
                                    .frame(width: max(8, geo.size.width * CGFloat(fixedDeposit.tenureProgress)), height: 10)
                            }
                        }
                        .frame(height: 10)
                        
                        HStack {
                            Text("Elapsed: \(elapsed) Days")
                            Spacer()
                            Text("Total: \(totalDays) Days (\(fixedDeposit.tenureSummaryText))")
                            Spacer()
                            Text("Remaining: \(remaining) Days")
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    }
                }
                .padding(18)
                .background(RoundedRectangle(cornerRadius: 18).fill(AppTheme.heroGradient))
                
                // Duplicate Bank Deduction Warning (when both statement debit & FD Creation debit exist)
                if !linkedFDCreationTransactions.isEmpty && !matchingStatementDebits.isEmpty,
                   let dupMatch = matchingStatementDebits.first {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Duplicate Bank Balance Deduction Detected", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.warning)
                        Text("Your linked bank account already has an unlinked debit matching this deposit (\(dupMatch.transactionDate.formatted(date: .abbreviated, time: .omitted)) · \(dupMatch.txDescription) · \(dupMatch.amount.formattedINR())), in addition to the auto-created FD Creation debit.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            showRemoveDuplicateDebitConfirm = true
                        } label: {
                            Label("Remove Duplicate FD Creation Debit (+\(dupMatch.amount.formattedINR()))", systemImage: "arrow.uturn.backward.circle.fill")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppTheme.warning)
                    }
                    .padding(14)
                    .background(AppTheme.warning.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(AppTheme.warning.opacity(0.35), lineWidth: 1)
                    )
                }

                // Action Buttons when FD is Open
                if fixedDeposit.status.isOpen {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            Button {
                                startPrematureClosure = false
                                showMaturitySheet = true
                            } label: {
                                Label("Maturity / Close / Renew", systemImage: "checkmark.seal.fill")
                                    .font(.subheadline.weight(.bold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(urgency == .actionRequired ? AppTheme.loss : AppTheme.accent)
                            
                            Button {
                                startPrematureClosure = true
                                showMaturitySheet = true
                            } label: {
                                Label("Premature Close", systemImage: "xmark.circle")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.bordered)
                            .tint(AppTheme.warning)
                        }
                        
                        HStack(spacing: 10) {
                            if fixedDeposit.isRecurringDeposit {
                                Button {
                                    recordNextRDInstallment()
                                } label: {
                                    Label("Pay RD Installment", systemImage: "plus.circle.fill")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.teal)
                            }
                            
                            Button {
                                showManualPayoutSheet = true
                            } label: {
                                Label("Record Interest / TDS", systemImage: "indianrupeesign.circle")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            
                            Button {
                                confirmedMaturityInput = fixedDeposit.bankConfirmedMaturityAmount.map { "\($0)" } ?? "\(fixedDeposit.projectedMaturityAmount)"
                                showEditConfirmedMaturity = true
                            } label: {
                                Label("Adjust Maturity", systemImage: "pencil")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                
                // Core FD Financial Summary Card
                VStack(alignment: .leading, spacing: 10) {
                    Text(fixedDeposit.isRecurringDeposit ? "Recurring Deposit Summary" : "Fixed Deposit Summary")
                        .font(.headline)
                    Divider()
                    
                    infoRow("Deposit Type", fixedDeposit.depositKind.rawValue)
                    infoRow("Bank", fixedDeposit.bankAccount?.bankName ?? "—")
                    infoRow("Linked Account", fixedDeposit.bankAccount?.displayTitle ?? "—")
                    if fixedDeposit.isRecurringDeposit {
                        infoRow("Monthly Installment", (fixedDeposit.monthlyInstallment ?? Decimal.zero).formattedINR())
                        infoRow("Installments Paid", "\(fixedDeposit.installmentsPaidCount ?? 1) / \(fixedDeposit.totalInstallmentsCount ?? 12)")
                        infoRow("Total Deposited So Far", fixedDeposit.principalAmount.formattedINR())
                    } else {
                        infoRow("Principal Invested", fixedDeposit.principalAmount.formattedINR())
                    }
                    infoRow("Booking Date", fixedDeposit.bookingDate.formatted(date: .abbreviated, time: .omitted))
                    infoRow("Maturity Date", fixedDeposit.maturityDate.formatted(date: .abbreviated, time: .omitted))
                    infoRow("Interest Rate", "\(fixedDeposit.interestRate.doubleValue.formatted2)% p.a.")
                    infoRow("Interest Type", "\(fixedDeposit.interestType.rawValue) (\(fixedDeposit.interestType == .cumulative ? fixedDeposit.compoundingFrequency.rawValue : fixedDeposit.payoutFrequency.rawValue))")
                    infoRow("Calculation Convention", fixedDeposit.calculationConvention.rawValue)
                    
                    Divider()
                    
                    infoRow("Accrued Interest to Date", fixedDeposit.accruedInterestToDate().formattedINR(), valueColor: AppTheme.profit)
                    infoRow("Credited / Realized Interest", fixedDeposit.totalCreditedGrossInterest.formattedINR(), valueColor: AppTheme.accent)
                    infoRow("TDS Deducted", fixedDeposit.tdsDeductedTotal.formattedINR())
                    infoRow("Expected Total Interest", fixedDeposit.expectedTotalInterest.formattedINR(), valueColor: AppTheme.profit)
                    infoRow("Expected Maturity Amount", fixedDeposit.effectiveExpectedMaturityAmount.formattedINR(), valueColor: AppTheme.accent)
                    if let confirmed = fixedDeposit.bankConfirmedMaturityAmount {
                        infoRow("Bank-Confirmed Override", confirmed.formattedINR(), valueColor: .teal)
                    }
                    if let actual = fixedDeposit.actualMaturityAmount {
                        infoRow("Actual Maturity Amount", actual.formattedINR(), valueColor: AppTheme.profit)
                    }
                    if !linkedFDCreationTransactions.isEmpty {
                        HStack {
                            Text("Bank Creation Debit")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Remove Auto-Debit") {
                                showRemoveDuplicateDebitConfirm = true
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.loss)
                        }
                    } else {
                        infoRow("Bank Creation Debit", "Not deducted on FD creation (statement-backed)")
                    }
                    if let nominee = fixedDeposit.nominee, !nominee.isEmpty {
                        infoRow("Nominee", nominee)
                    }
                    if let notes = fixedDeposit.notes, !notes.isEmpty {
                        infoRow("Notes", notes)
                    }
                }
                .modifier(AppTheme.cardStyle())
                
                // Periodic Payout Schedule (for Non-Cumulative FDs or Maturity overview)
                if !payoutSchedule.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(fixedDeposit.interestType == .cumulative ? "Maturity Payout Schedule" : "Periodic Interest Payout Schedule")
                            .font(.headline)
                        Divider()
                        
                        ForEach(payoutSchedule) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.dueDate.formatted(date: .abbreviated, time: .omitted))
                                        .font(.subheadline.weight(.semibold))
                                    Text("\(item.daysInPeriod) days · Projected: \(item.projectedGrossAmount.formattedINR())")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if item.isPaid, let tx = item.matchedTransaction {
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Label("Paid", systemImage: "checkmark.circle.fill")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(AppTheme.profit)
                                        Text(tx.netInterest.formattedINR())
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                } else if fixedDeposit.status.isOpen && fixedDeposit.interestType == .nonCumulative {
                                    Button("Credit Payout") {
                                        creditScheduledPayout(item)
                                    }
                                    .font(.caption.weight(.bold))
                                    .buttonStyle(.borderedProminent)
                                    .tint(AppTheme.profit)
                                    .controlSize(.small)
                                } else {
                                    Text(item.dueDate <= Date() ? "Pending" : "Scheduled")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 3)
                            Divider()
                        }
                    }
                    .modifier(AppTheme.cardStyle())
                }
                
                // Interest Transactions History
                if !fixedDeposit.interestTransactions.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Recorded Interest Credits (\(fixedDeposit.interestTransactions.count))")
                            .font(.headline)
                        Divider()
                        ForEach(fixedDeposit.interestTransactions.sorted(by: { $0.creditDate > $1.creditDate })) { tx in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tx.interestKind.rawValue)
                                        .font(.subheadline.weight(.semibold))
                                    Text("\(tx.creditDate.formatted(date: .abbreviated, time: .omitted)) · \(tx.financialYear)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("+\(tx.grossInterest.formattedINR())")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(AppTheme.profit)
                                    if tx.tdsAmount > 0 {
                                        Text("TDS: \(tx.tdsAmount.formattedINR()) · Net: \(tx.netInterest.formattedINR())")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            Divider()
                        }
                    }
                    .modifier(AppTheme.cardStyle())
                }
                
                // Renewal Lineage Timeline
                if renewalChain.count > 1 || !fixedDeposit.renewalHistories.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("FD Renewal Lineage")
                            .font(.headline)
                        Divider()
                        
                        ForEach(Array(renewalChain.enumerated()), id: \.element.id) { idx, node in
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(node.id == fixedDeposit.id ? AppTheme.accent : Color.secondary.opacity(0.4))
                                    .frame(width: 10, height: 10)
                                
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text("Gen \(idx + 1): \(node.displayName)")
                                            .font(.subheadline.weight(node.id == fixedDeposit.id ? .bold : .medium))
                                        if node.id == fixedDeposit.id {
                                            Text("(Current)")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(AppTheme.accent)
                                        }
                                    }
                                    Text("Principal: \(node.principalAmount.formattedINR()) · \(node.interestRate.doubleValue.formatted2)% · \(node.bookingDate.formatted(date: .abbreviated, time: .omitted)) → \(node.maturityDate.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(node.status.rawValue)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(node.status.color)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .modifier(AppTheme.cardStyle())
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(fixedDeposit.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showMaturitySheet) {
            FDMaturityWorkflowSheet(fixedDeposit: fixedDeposit, initialPremature: startPrematureClosure)
        }
        .sheet(isPresented: $showManualPayoutSheet) {
            FDManualInterestSheet(fixedDeposit: fixedDeposit)
        }
        .alert("Bank-Confirmed Maturity Amount", isPresented: $showEditConfirmedMaturity) {
            TextField("Confirmed Maturity Amount (₹)", text: $confirmedMaturityInput)
                .keyboardType(.decimalPad)
            Button("Clear Override", role: .destructive) {
                fixedDeposit.bankConfirmedMaturityAmount = nil
                fixedDeposit.updatedAt = Date()
                try? modelContext.save()
            }
            Button("Save") {
                if let val = Decimal(string: confirmedMaturityInput.trimmingCharacters(in: .whitespaces)), val > 0 {
                    fixedDeposit.bankConfirmedMaturityAmount = val
                    fixedDeposit.updatedAt = Date()
                    try? modelContext.save()
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Adjust the maturity value to match your bank's exact FD receipt.")
        }
        .alert("Fixed Deposit", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK") { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
        .confirmationDialog(
            "Remove Auto-Created FD Bank Debit?",
            isPresented: $showRemoveDuplicateDebitConfirm,
            titleVisibility: .visible
        ) {
            Button("Remove FD Creation Debit", role: .destructive) {
                removeDuplicateFDCreationDebit()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This deletes the auto-generated 'FD Creation' debit entry from \(fixedDeposit.bankAccount?.displayTitle ?? "the bank account") and recalculates the bank balance without deleting this Fixed Deposit.")
        }
    }
    
    private func infoRow(_ label: String, _ value: String, valueColor: Color = .primary) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
        }
    }
    
    private func creditScheduledPayout(_ item: FDScheduledPayout) {
        do {
            _ = try BankingService.recordFDInterestPayout(
                fd: fixedDeposit,
                grossInterest: item.projectedGrossAmount,
                creditDate: item.dueDate,
                creditToBankAccount: true,
                schedulePeriodKey: item.periodKey,
                isAutoGenerated: true,
                notes: "Scheduled \(fixedDeposit.payoutFrequency.rawValue) payout",
                in: modelContext
            )
            alertMessage = "Interest payout of \(item.projectedGrossAmount.formattedINR()) credited to \(fixedDeposit.bankAccount?.displayTitle ?? "bank account")."
        } catch {
            alertMessage = error.localizedDescription
        }
    }
    
    private func recordNextRDInstallment() {
        do {
            _ = try BankingService.recordRDInstallment(
                rd: fixedDeposit,
                date: Date(),
                debitFromBankBalance: fixedDeposit.deductFromBankBalance,
                in: modelContext
            )
            alertMessage = "Recorded RD installment #\((fixedDeposit.installmentsPaidCount ?? 1)) (\((fixedDeposit.monthlyInstallment ?? 0).formattedINR()))."
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func removeDuplicateFDCreationDebit() {
        do {
            let removed = try BankingService.removeFDCreationBankDebit(for: fixedDeposit, in: modelContext)
            if removed > 0 {
                alertMessage = "Removed \(removed) FD Creation debit entry. Linked bank balance has been recalculated."
            } else {
                alertMessage = "No auto-generated FD Creation debit was found on the linked bank account."
            }
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}

struct FDManualInterestSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let fixedDeposit: FixedDeposit
    
    @State private var grossStr = ""
    @State private var tdsStr = ""
    @State private var creditDate = Date()
    @State private var creditToBank = true
    @State private var notes = ""
    @State private var errorMessage: String?
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Fixed Deposit") {
                    LabeledContent("FD", value: fixedDeposit.displayName)
                    LabeledContent("Linked Account", value: fixedDeposit.bankAccount?.displayTitle ?? "—")
                }
                Section("Interest Credit") {
                    TextField("Gross Interest (₹)", text: $grossStr)
                        .keyboardType(.decimalPad)
                    TextField("TDS Deducted (Optional, ₹)", text: $tdsStr)
                        .keyboardType(.decimalPad)
                    DatePicker("Credit Date", selection: $creditDate, displayedComponents: .date)
                    Toggle("Credit Net Interest to Bank Balance", isOn: $creditToBank)
                        .tint(AppTheme.accent)
                    TextField("Notes (Optional)", text: $notes)
                }
            }
            .navigationTitle("Record FD Interest")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .bold()
                        .disabled((Decimal(string: grossStr) ?? 0) <= 0)
                }
            }
            .onAppear {
                creditToBank = (fixedDeposit.interestType == .nonCumulative)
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
        guard let gross = Decimal(string: grossStr.trimmingCharacters(in: .whitespaces)), gross > 0 else { return }
        let tds = Decimal(string: tdsStr.trimmingCharacters(in: .whitespaces)) ?? Decimal.zero
        do {
            _ = try BankingService.recordFDInterestPayout(
                fd: fixedDeposit,
                grossInterest: gross,
                tdsAmount: tds,
                creditDate: creditDate,
                creditToBankAccount: creditToBank,
                schedulePeriodKey: nil,
                isAutoGenerated: false,
                notes: notes.isEmpty ? nil : notes,
                in: modelContext
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
