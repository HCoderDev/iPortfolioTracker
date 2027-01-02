//
//  BankAccountDetailView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData
import Charts

struct BankAccountDetailView: View {
    @Environment(\.modelContext) private var modelContext
    let account: BankAccount
    
    @State private var txSheetContext: BankTransactionSheetContext?
    @State private var showTransferSheet = false
    @State private var showCreateFD = false
    @State private var showCreateCard = false
    @State private var cardToPay: CreditCard?
    @State private var showEditAccount = false
    @State private var showArchiveAlert = false
    @State private var showStatementImportSheet = false
    @State private var showStatementExportSheet = false
    @State private var showPromptCopiedToast = false
    @State private var typeFilter: BankTransactionType? = nil
    @State private var transactionToEdit: BankTransaction?
    @State private var transactionToDelete: BankTransaction?
    @State private var ledgerAlertMessage: String?
    
    private var currentFY: String {
        BankingCalculator.indianFinancialYear(for: Date())
    }
    
    private var sortedTransactions: [BankTransaction] {
        account.transactions
            .filter { typeFilter == nil || $0.transactionType == typeFilter }
            .sorted {
                if $0.transactionDate == $1.transactionDate {
                    return $0.createdAt > $1.createdAt
                }
                return $0.transactionDate > $1.transactionDate
            }
    }
    
    private var balanceHistoryPoints: [(index: Int, date: Date, balance: Double)] {
        BankingCalculator.balanceHistory(for: account).enumerated().map { idx, item in
            (idx, item.date, item.balance.doubleValue)
        }
    }
    
    private var interestThisFY: Decimal {
        account.passiveIncomeEntries
            .filter { $0.isValidBankPassiveIncome && $0.financialYear == currentFY }
            .reduce(Decimal.zero) { $0 + $1.grossAmount }
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                // Hero Balance Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(account.bankName) · \(account.accountType.rawValue)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white.opacity(0.85))
                            Text(account.nickname)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.white)
                            Text(account.maskedAccountNumber)
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        Spacer()
                        Text(account.status.rawValue)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.2))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    
                    Text(account.currentBalance.formattedINR())
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    
                    HStack {
                        Text("Interest Rate: \(account.interestRate.doubleValue.formatted2)%")
                        Spacer()
                        Text("FY Interest: \(interestThisFY.formattedINR())")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                }
                .padding(18)
                .background(RoundedRectangle(cornerRadius: 18).fill(AppTheme.heroGradient))
                
                // Quick Action Bar
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if account.isCashInHand || account.accountType == .cash {
                            Button { txSheetContext = BankTransactionSheetContext(account: account, initialType: .cashSpend) } label: {
                                Label("Spend Cash", systemImage: "bag.fill")
                            }.buttonStyle(.borderedProminent).tint(AppTheme.warning).controlSize(.small)
                            
                            Button { txSheetContext = BankTransactionSheetContext(account: account, initialType: .deposit) } label: {
                                Label("Add Cash", systemImage: "plus.circle.fill")
                            }.buttonStyle(.borderedProminent).tint(AppTheme.profit).controlSize(.small)
                            
                            Button { showTransferSheet = true } label: {
                                Label("Transfer", systemImage: "arrow.left.arrow.right")
                            }.buttonStyle(.bordered).controlSize(.small)

                            Button { showStatementExportSheet = true } label: {
                                Label("Export XLSX", systemImage: "square.and.arrow.up")
                            }.buttonStyle(.bordered).tint(AppTheme.accent).controlSize(.small)
                        } else {
                            Button { txSheetContext = BankTransactionSheetContext(account: account, initialType: .deposit) } label: {
                                Label("Add Money", systemImage: "plus.circle.fill")
                            }.buttonStyle(.borderedProminent).tint(AppTheme.profit).controlSize(.small)
                            
                            Button { txSheetContext = BankTransactionSheetContext(account: account, initialType: .withdrawal) } label: {
                                Label("Withdraw / Spend", systemImage: "minus.circle.fill")
                            }.buttonStyle(.borderedProminent).tint(AppTheme.loss).controlSize(.small)
                            
                            Button { showTransferSheet = true } label: {
                                Label("Transfer", systemImage: "arrow.left.arrow.right")
                            }.buttonStyle(.bordered).controlSize(.small)
                            
                            Button { txSheetContext = BankTransactionSheetContext(account: account, initialType: .interestCredit) } label: {
                                Label("Add Interest", systemImage: "percent")
                            }.buttonStyle(.bordered).controlSize(.small)
                            
                            Button { showCreateFD = true } label: {
                                Label("Create FD/RD", systemImage: "lock.shield.fill")
                            }.buttonStyle(.borderedProminent).tint(AppTheme.accentSecondary).controlSize(.small)
                            
                            Button { showCreateCard = true } label: {
                                Label("Add Card", systemImage: "creditcard.fill")
                            }.buttonStyle(.bordered).tint(.indigo).controlSize(.small)

                            Button { showStatementImportSheet = true } label: {
                                Label("Import / LLM Prompt", systemImage: "square.and.arrow.down")
                            }.buttonStyle(.bordered).tint(AppTheme.accent).controlSize(.small)

                            Button { showStatementExportSheet = true } label: {
                                Label("Export XLSX", systemImage: "square.and.arrow.up")
                            }.buttonStyle(.bordered).tint(AppTheme.accentSecondary).controlSize(.small)
                        }
                    }
                }
                
                // Account Details Card
                VStack(alignment: .leading, spacing: 8) {
                    Text("Account Details")
                        .font(.headline)
                    Divider()
                    detailRow("IFSC", account.ifsc ?? "—")
                    detailRow("Branch", account.branch ?? "—")
                    detailRow("Holder", account.accountHolder ?? "—")
                    detailRow("Calc / Credit Freq", "\(account.interestCalculationFrequency.rawValue) / \(account.interestCreditFrequency.rawValue)")
                    detailRow("Opening Balance", "\(account.openingBalance.formattedINR()) on \(account.openingBalanceDate.formatted(date: .abbreviated, time: .omitted))")
                    if let notes = account.notes, !notes.isEmpty {
                        detailRow("Notes", notes)
                    }
                }
                .modifier(AppTheme.cardStyle())
                
                // Balance History Chart
                if balanceHistoryPoints.count >= 2 {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Balance History")
                            .font(.headline)
                        Divider()
                        Chart(balanceHistoryPoints, id: \.date) { pt in
                            AreaMark(
                                x: .value("Date", pt.date),
                                y: .value("Balance", pt.balance)
                            )
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [AppTheme.accent.opacity(0.24), AppTheme.accent.opacity(0.02)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            LineMark(
                                x: .value("Date", pt.date),
                                y: .value("Balance", pt.balance)
                            )
                            .foregroundStyle(AppTheme.accent)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        }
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
                    .modifier(AppTheme.cardStyle())
                }
                
                // Linked Fixed Deposits
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Linked Fixed Deposits (\(account.fixedDeposits.count))")
                            .font(.headline)
                        Spacer()
                        Button("New FD") { showCreateFD = true }
                            .font(.caption.weight(.bold))
                    }
                    Divider()
                    if account.fixedDeposits.isEmpty {
                        Text("No fixed deposits linked to this account yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(account.fixedDeposits.sorted(by: { $0.maturityDate < $1.maturityDate })) { fd in
                            NavigationLink(destination: FixedDepositDetailView(fixedDeposit: fd)) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(fd.displayName)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text("Principal: \(fd.principalAmount.formattedINR()) · \(fd.interestRate.doubleValue.formatted2)% · Matures \(fd.maturityDate.formatted(date: .abbreviated, time: .omitted))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(fd.status.isOpen ? fd.currentValuation().formattedINR() : fd.status.rawValue)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(fd.status.color)
                                        Text("\(fd.remainingDays())d left")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
                .modifier(AppTheme.cardStyle())
                
                // Linked Credit Cards (for bank accounts)
                if !account.isCashInHand && account.accountType != .cash {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Credit Cards (\(account.creditCards.count))")
                                .font(.headline)
                            Spacer()
                            Button("Add Card") { showCreateCard = true }
                                .font(.caption.weight(.bold))
                        }
                        Divider()
                        if account.creditCards.isEmpty {
                            Text("No credit cards added under this bank yet.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(account.creditCards.sorted(by: { $0.cardName < $1.cardName })) { card in
                                HStack {
                                    NavigationLink(destination: CreditCardDetailView(creditCard: card)) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(card.displayTitle)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                            Text("Limit: \(card.creditLimit.formattedINR()) · Avail: \(card.availableCredit.formattedINR())")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 3) {
                                        Text(card.currentOutstanding.formattedINR())
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(card.currentOutstanding > 0 ? AppTheme.loss : AppTheme.profit)
                                        if card.currentOutstanding > 0 {
                                            Button("Pay Bill") {
                                                cardToPay = card
                                            }
                                            .font(.caption2.weight(.bold))
                                            .buttonStyle(.borderedProminent)
                                            .tint(AppTheme.profit)
                                            .controlSize(.mini)
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                                Divider()
                            }
                        }
                    }
                    .modifier(AppTheme.cardStyle())
                }
                
                // Individual Account Statement / Transactions
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Account Statement (\(sortedTransactions.count))")
                            .font(.headline)
                        Spacer()
                        Menu {
                            Button("All Types") { typeFilter = nil }
                            ForEach(BankTransactionType.allCases) { t in
                                Button(t.rawValue) { typeFilter = t }
                            }
                        } label: {
                            Label(typeFilter?.rawValue ?? "Filter", systemImage: "line.3.horizontal.decrease.circle")
                                .font(.caption.weight(.semibold))
                        }
                    }
                    Divider()
                    if sortedTransactions.isEmpty {
                        Text("No transactions match the selected filter.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(sortedTransactions) { tx in
                            BankTransactionRow(
                                tx: tx,
                                onEdit: { transactionToEdit = tx },
                                onDelete: { transactionToDelete = tx }
                            )
                            Divider()
                        }
                    }
                }
                .modifier(AppTheme.cardStyle())
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(account.nickname)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { showStatementImportSheet = true } label: {
                        Label("Import Statement (Excel / CSV)", systemImage: "square.and.arrow.down")
                    }
                    Button { showStatementExportSheet = true } label: {
                        Label("Export Statement (.xlsx)", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        let start = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
                        let prompt = BankStatementImportEngine.generateLLMPrompt(
                            for: account,
                            startDate: start,
                            endDate: Date(),
                            existingTransactions: account.transactions
                        )
                        UIPasteboard.general.string = prompt
                        withAnimation { showPromptCopiedToast = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                            withAnimation { showPromptCopiedToast = false }
                        }
                    } label: {
                        Label("Copy LLM Prompt (Last 1 Month)", systemImage: "doc.on.doc")
                    }
                    Divider()
                    Button { showEditAccount = true } label: {
                        Label("Edit Account", systemImage: "pencil")
                    }
                    Button {
                        showArchiveAlert = true
                    } label: {
                        Label(
                            account.status == .archived ? "Restore Account" : "Archive Account",
                            systemImage: account.status == .archived ? "tray.and.arrow.up" : "archivebox"
                        )
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(item: $txSheetContext) { ctx in
            BankTransactionSheet(account: ctx.account, initialType: ctx.initialType)
        }
        .sheet(isPresented: $showTransferSheet) {
            BankTransferSheet(preselectedSource: account)
        }
        .sheet(isPresented: $showCreateFD) {
            CreateFixedDepositSheet(preselectedAccount: account)
        }
        .sheet(isPresented: $showCreateCard) {
            CreateCreditCardSheet(preselectedAccount: account)
        }
        .sheet(item: $cardToPay) { card in
            PayCreditCardBillSheet(card: card, preselectedBankAccount: account)
        }
        .sheet(isPresented: $showEditAccount) {
            BankAccountFormSheet(accountToEdit: account)
        }
        .sheet(item: $transactionToEdit) { tx in
            EditBankTransactionSheet(transaction: tx)
        }
        .sheet(isPresented: $showStatementImportSheet) {
            BankStatementImportView(account: account)
        }
        .sheet(isPresented: $showStatementExportSheet) {
            BankStatementExportView(account: account)
        }
        .overlay(alignment: .top) {
            if showPromptCopiedToast {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(AppTheme.profit)
                    Text("LLM Statement Prompt Copied!")
                        .font(.caption.weight(.bold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial)
                .clipShape(Capsule())
                .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                .padding(.top, 10)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .confirmationDialog(
            "Delete Statement Entry?",
            isPresented: Binding(
                get: { transactionToDelete != nil },
                set: { if !$0 { transactionToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Entry", role: .destructive) {
                if let tx = transactionToDelete {
                    do {
                        try BankingService.deleteBankTransaction(tx, in: modelContext)
                    } catch {
                        ledgerAlertMessage = error.localizedDescription
                    }
                    transactionToDelete = nil
                }
            }
            Button("Cancel", role: .cancel) { transactionToDelete = nil }
        } message: {
            if let tx = transactionToDelete, tx.transferGroupId != nil {
                Text("Deleting this transfer entry will remove both the debit and credit sides across the linked accounts.")
            } else {
                Text("This will delete the statement entry and recalculate the account balance.")
            }
        }
        .alert("Statement Error", isPresented: Binding(
            get: { ledgerAlertMessage != nil },
            set: { if !$0 { ledgerAlertMessage = nil } }
        )) {
            Button("OK") { ledgerAlertMessage = nil }
        } message: {
            Text(ledgerAlertMessage ?? "")
        }
        .alert(account.status == .archived ? "Restore Account?" : "Archive Account?", isPresented: $showArchiveAlert) {
            Button("Cancel", role: .cancel) { }
            Button(account.status == .archived ? "Restore" : "Archive") {
                account.status = (account.status == .archived) ? .active : .archived
                account.updatedAt = Date()
                try? modelContext.save()
            }
        } message: {
            Text(account.status == .archived
                 ? "This account will be restored to active status and included in net worth."
                 : "Archived accounts are hidden from active lists and excluded from active balances while preserving complete history.")
        }
    }
    
    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.weight(.semibold))
                .multilineTextAlignment(.trailing)
        }
    }
}

struct BankTransactionRow: View {
    @Environment(\.modelContext) private var modelContext
    let tx: BankTransaction
    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: tx.transactionType.icon)
                .font(.subheadline)
                .foregroundStyle(tx.entrySide == .credit ? AppTheme.profit : AppTheme.loss)
                .frame(width: 28, height: 28)
                .background((tx.entrySide == .credit ? AppTheme.profit : AppTheme.loss).opacity(0.12))
                .clipShape(Circle())
            
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tx.txDescription)
                        .font(.subheadline.weight(.medium))
                    if tx.linkedExpenseId != nil {
                        Text("EXPENSE")
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(AppTheme.warning.opacity(0.18))
                            .foregroundStyle(AppTheme.warning)
                            .clipShape(Capsule())
                    } else if tx.transferGroupId != nil || tx.transactionType.isTransfer {
                        Text(tx.transferGroupId != nil ? "TRANSFER (PAIRED)" : "TRANSFER")
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.indigo.opacity(0.16))
                            .foregroundStyle(.indigo)
                            .clipShape(Capsule())
                    } else if tx.isSalaryCredit {
                        Text("SALARY")
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.teal.opacity(0.18))
                            .foregroundStyle(Color.teal)
                            .clipShape(Capsule())
                    } else if tx.transactionType.isInterestIncome && tx.account?.isCashInHand != true && tx.account?.accountType != .cash {
                        Text("PASSIVE INCOME")
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(AppTheme.profit.opacity(0.15))
                            .foregroundStyle(AppTheme.profit)
                            .clipShape(Capsule())
                    } else if tx.transactionType.isInvestmentFlow {
                        Text("INVESTMENT")
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(AppTheme.accent.opacity(0.15))
                            .foregroundStyle(AppTheme.accent)
                            .clipShape(Capsule())
                    }
                }
                HStack(spacing: 6) {
                    Text(tx.transactionDate.formatted(date: .abbreviated, time: .omitted))
                    Text("·")
                    Text(tx.transactionType.rawValue)
                    if let ref = tx.referenceNumber, !ref.isEmpty {
                        Text("· Ref: \(ref)")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                if let notes = tx.notes, !notes.isEmpty {
                    Text(notes)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 2) {
                let prefix = tx.entrySide == .credit ? "+" : "-"
                Text(tx.amount == 0 ? "₹0.00" : "\(prefix)\(tx.amount.formattedINR())")
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(tx.amount == 0 ? .secondary : (tx.entrySide == .credit ? AppTheme.profit : AppTheme.loss))
                Text(tx.entrySide.rawValue.uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            
            if onEdit != nil || onDelete != nil || tx.canToggleSalaryStatus {
                Menu {
                    if tx.canToggleSalaryStatus {
                        Button {
                            toggleSalaryStatus()
                        } label: {
                            Label(
                                tx.isSalaryCredit ? "Unmark as Salary" : "Mark as Salary",
                                systemImage: tx.isSalaryCredit ? "briefcase" : "briefcase.fill"
                            )
                        }
                    }
                    if let onEdit {
                        Button {
                            onEdit()
                        } label: {
                            Label("Edit Entry", systemImage: "pencil")
                        }
                    }
                    if let onDelete {
                        Button(role: .destructive) {
                            onDelete()
                        } label: {
                            Label("Delete Entry", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 4)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            onEdit?()
        }
        .contextMenu {
            if tx.canToggleSalaryStatus {
                Button {
                    toggleSalaryStatus()
                } label: {
                    Label(
                        tx.isSalaryCredit ? "Unmark as Salary" : "Mark as Salary",
                        systemImage: tx.isSalaryCredit ? "briefcase" : "briefcase.fill"
                    )
                }
            }
            if let onEdit {
                Button {
                    onEdit()
                } label: {
                    Label("Edit Statement Entry", systemImage: "pencil")
                }
            }
            if let onDelete {
                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("Delete Statement Entry", systemImage: "trash")
                }
            }
        }
    }

    private func toggleSalaryStatus() {
        let newType: BankTransactionType = tx.isSalaryCredit ? .deposit : .salaryCredit
        let prev = tx.transactionType.rawValue
        tx.transactionType = newType
        tx.account?.updatedAt = Date()
        let stamp = Date().formatted(date: .abbreviated, time: .shortened)
        let entryNote = "Marked \(newType.rawValue) (was \(prev)) on \(stamp)"
        tx.auditLog = (tx.auditLog ?? "").isEmpty ? entryNote : "\(tx.auditLog!)\n\(entryNote)"
        try? modelContext.save()
    }
}
