//
//  EditBankTransactionSheet.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct EditBankTransactionSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<ExpenseCategory> { !$0.isArchived }, sort: \ExpenseCategory.name) private var activeExpenseCategories: [ExpenseCategory]
    @Query(sort: \BankAccount.nickname) private var allAccounts: [BankAccount]
    
    let transaction: BankTransaction
    
    @State private var txType: BankTransactionType = .deposit
    @State private var linkedIncome: PassiveIncomeEntry?
    @State private var linkedFDInterest: FDInterestTransaction?
    @State private var existingPeerTransaction: BankTransaction?
    @State private var amountStr = ""
    @State private var tdsStr = ""
    @State private var date = Date()
    @State private var descriptionText = ""
    @State private var referenceNumber = ""
    @State private var notes = ""
    @State private var entrySide: LedgerEntrySide = .credit
    @State private var isTransferMode = false
    @State private var isTransferOut = true
    @State private var selectedCounterpartyAccount: BankAccount?
    @State private var selectedExistingPeerToLink: BankTransaction?
    @State private var deletePeerWhenUnlinking = true
    @State private var linkAsExpense = false
    @State private var selectedExpenseCategory: ExpenseCategory?
    @State private var expenseMerchant = ""
    @State private var showDeleteConfirmation = false
    @State private var errorMessage: String?
    
    private var isCashAccount: Bool {
        transaction.account?.isCashInHand == true || transaction.account?.accountType == .cash
    }

    private var otherAccounts: [BankAccount] {
        let curId = transaction.account?.id
        return allAccounts.filter { acc in
            guard acc.id != curId else { return false }
            if acc.status != .archived { return true }
            return acc.id == transaction.counterpartyAccountId || acc.id == existingPeerTransaction?.account?.id
        }
    }

    private var creditTypes: [BankTransactionType] {
        BankTransactionType.manualCreditTypes(forCashAccount: isCashAccount)
    }

    private var debitTypes: [BankTransactionType] {
        BankTransactionType.manualDebitTypes(forCashAccount: isCashAccount)
    }
    
    private var effectiveSide: LedgerEntrySide {
        if isTransferMode {
            return isTransferOut ? .debit : .credit
        }
        return txType == .adjustment ? entrySide : txType.defaultSide
    }

    private var isEligibleForExpenseLinking: Bool {
        if isTransferMode || txType.isTransfer { return false }
        if txType == .adjustment {
            return entrySide == .debit
        }
        return txType.canLinkAsExpense && effectiveSide == .debit
    }
    
    private var isInterestLinked: Bool {
        linkedIncome != nil || linkedFDInterest != nil
    }

    private var showsTDSField: Bool {
        !isTransferMode && (linkedFDInterest != nil || txType == .interestCredit)
    }
    
    private var isTransfer: Bool {
        transaction.transferGroupId != nil
    }

    private var isTypeLocked: Bool {
        linkedFDInterest != nil ||
        transaction.linkedFDId != nil ||
        transaction.linkedCreditCardTransactionId != nil ||
        transaction.transactionType == .openingBalance ||
        transaction.transactionType == .fdRenewal
    }

    private var matchingUnlinkedPeers: [BankTransaction] {
        guard isTransferMode,
              transaction.transferGroupId == nil,
              let cp = selectedCounterpartyAccount,
              let amt = Decimal(string: amountStr.trimmingCharacters(in: .whitespaces)),
              amt > 0 else {
            return []
        }
        return BankingService.matchingUnlinkedPeers(
            forDate: date,
            amount: amt,
            isTransferOut: isTransferOut,
            in: cp
        )
    }
    
    private var deleteConfirmationMessage: String {
        if isTransfer {
            return "This is an inter-account transfer. Deleting it will remove BOTH the debit and credit entries across the linked accounts and recalculate both balances."
        }
        if isInterestLinked {
            return "Deleting this interest entry will also remove the linked Passive Income / FD Interest record and recalculate the account balance."
        }
        if txType == .openingBalance {
            return "Deleting the Opening Balance entry will reset the account's opening balance to ₹0.00 and recalculate the current balance."
        }
        return "Are you sure you want to delete this statement entry? The account balance will be recalculated automatically."
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Statement Entry Info") {
                    LabeledContent("Account", value: transaction.account?.displayTitle ?? "—")
                    if isTypeLocked {
                        LabeledContent("Type", value: transaction.transactionType.rawValue)
                        Text("Transaction type is locked for opening balances, fixed deposits, and credit card bill payments (amount, date, and details remain editable).")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else if !isTransferMode {
                        Picker("Type", selection: $txType) {
                            Section("Credit (+ Balance)") {
                                ForEach(creditTypes) { t in
                                    Label(t.rawValue, systemImage: t.icon).tag(t)
                                }
                                Label(BankTransactionType.bankTransferIn.rawValue, systemImage: BankTransactionType.bankTransferIn.icon)
                                    .tag(BankTransactionType.bankTransferIn)
                            }
                            Section("Debit (- Balance)") {
                                ForEach(debitTypes) { t in
                                    Label(t.rawValue, systemImage: t.icon).tag(t)
                                }
                                Label(BankTransactionType.bankTransferOut.rawValue, systemImage: BankTransactionType.bankTransferOut.icon)
                                    .tag(BankTransactionType.bankTransferOut)
                            }
                            Section("Flexible") {
                                Label(BankTransactionType.adjustment.rawValue, systemImage: BankTransactionType.adjustment.icon)
                                    .tag(BankTransactionType.adjustment)
                            }
                        }
                    } else {
                        LabeledContent("Type", value: isTransferOut ? BankTransactionType.bankTransferOut.rawValue : BankTransactionType.bankTransferIn.rawValue)
                    }

                    if !isTypeLocked && !isTransferMode && effectiveSide == .credit && !showsTDSField && !txType.isInterestIncome && !txType.isInvestmentFlow {
                        Toggle(
                            "Mark as Salary Income",
                            isOn: Binding(
                                get: { txType == .salaryCredit },
                                set: { isSalary in
                                    txType = isSalary ? .salaryCredit : .deposit
                                }
                            )
                        )
                        .tint(.teal)
                    }

                    LabeledContent("Effect on Balance") {
                        let shownSide = isTypeLocked ? transaction.entrySide : effectiveSide
                        Text(shownSide == .credit ? "Credit (+ Balance)" : "Debit (- Balance)")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background((shownSide == .credit ? AppTheme.profit : AppTheme.loss).opacity(0.14))
                            .foregroundStyle(shownSide == .credit ? AppTheme.profit : AppTheme.loss)
                            .clipShape(Capsule())
                    }

                    if !isTransferMode && (linkedFDInterest != nil || txType == .interestCredit) {
                        Label("Synced with Passive Income: interest edits update gross interest, TDS, and net credit.", systemImage: "indianrupeesign.circle")
                            .font(.caption)
                            .foregroundStyle(AppTheme.profit)
                    } else if !isTypeLocked && !isTransferMode && effectiveSide == .credit {
                        Label("Statement credit only — not counted as Bank Passive Income (dividends & other passive incomes are tracked separately).", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if !isTypeLocked && (!otherAccounts.isEmpty || isTransfer) {
                    Section("Inter-Bank Transfer") {
                        Toggle("Linked Inter-Bank Transfer", isOn: $isTransferMode)
                            .tint(.indigo)

                        if isTransferMode {
                            Picker("Direction", selection: $isTransferOut) {
                                Text("Transfer Out (This → Other)").tag(true)
                                Text("Transfer In (Other → This)").tag(false)
                            }
                            .pickerStyle(.segmented)

                            Picker("Other Account", selection: $selectedCounterpartyAccount) {
                                if selectedCounterpartyAccount == nil {
                                    Text("Select Account").tag(nil as BankAccount?)
                                }
                                ForEach(otherAccounts) { acc in
                                    Text("\(acc.displayTitle) (\(acc.maskedAccountNumber))")
                                        .tag(acc as BankAccount?)
                                }
                            }

                            if let cp = selectedCounterpartyAccount,
                               let amt = Decimal(string: amountStr.trimmingCharacters(in: .whitespaces)),
                               amt > 0 {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(isTransfer ? "Both Accounts Will Update Automatically:" : "Linked Transfer Impact:")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.indigo)
                                    Text("• \(transaction.account?.nickname ?? "Current"): \(isTransferOut ? "-" : "+")\(amt.formattedINR()) (\(isTransferOut ? "Transfer Out" : "Transfer In"))")
                                        .font(.caption2)
                                        .foregroundStyle(isTransferOut ? AppTheme.loss : AppTheme.profit)
                                    Text("• \(cp.nickname): \(isTransferOut ? "+" : "-")\(amt.formattedINR()) (\(isTransferOut ? "Transfer In" : "Transfer Out"))")
                                        .font(.caption2)
                                        .foregroundStyle(isTransferOut ? AppTheme.profit : AppTheme.loss)
                                }
                                .padding(.vertical, 2)
                            }

                            if transaction.transferGroupId == nil && !matchingUnlinkedPeers.isEmpty {
                                Picker("Counterparty Entry", selection: $selectedExistingPeerToLink) {
                                    Text("Create New Paired Entry").tag(nil as BankTransaction?)
                                    ForEach(matchingUnlinkedPeers) { peer in
                                        Text("Pair Existing: \(peer.transactionDate.formatted(date: .abbreviated, time: .omitted)) · \(peer.txDescription)")
                                            .tag(peer as BankTransaction?)
                                    }
                                }
                            }
                        } else if isTransfer {
                            Picker("Other Bank's Paired Entry", selection: $deletePeerWhenUnlinking) {
                                Text("Delete Counterparty Entry").tag(true)
                                Text("Keep as Standalone Entry").tag(false)
                            }
                            Text("Unlinking converts this entry to \(txType.rawValue) and \(deletePeerWhenUnlinking ? "removes" : "keeps standalone") the matching entry in \(existingPeerTransaction?.account?.displayTitle ?? "the other bank").")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                
                Section("Edit Details") {
                    if !isTypeLocked && !isTransferMode && txType == .adjustment {
                        Picker("Direction", selection: $entrySide) {
                            Text("Credit (+ Balance)").tag(LedgerEntrySide.credit)
                            Text("Debit (- Balance)").tag(LedgerEntrySide.debit)
                        }
                        .pickerStyle(.segmented)
                    }
                    
                    TextField(showsTDSField ? "Gross Interest Amount (₹)" : "Amount (₹)", text: $amountStr)
                        .keyboardType(.decimalPad)
                    
                    if showsTDSField {
                        TextField("TDS Deducted (₹)", text: $tdsStr)
                            .keyboardType(.decimalPad)
                    }
                    
                    DatePicker("Transaction Date", selection: $date, displayedComponents: .date)
                    TextField("Description", text: $descriptionText)
                    TextField("Reference / UTR # (Optional)", text: $referenceNumber)
                    TextField("Notes (Optional)", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }
                
                if isEligibleForExpenseLinking {
                    Section("Expense Linking (Optional)") {
                        Toggle("Link as Expense", isOn: $linkAsExpense)
                            .tint(AppTheme.warning)
                        if linkAsExpense {
                            Picker("Expense Category", selection: $selectedExpenseCategory) {
                                Text("Uncategorized").tag(nil as ExpenseCategory?)
                                ForEach(activeExpenseCategories) { cat in
                                    Label(cat.name, systemImage: cat.iconName).tag(cat as ExpenseCategory?)
                                }
                            }
                            TextField("Merchant (Optional)", text: $expenseMerchant)
                        }
                    }
                }
                
                if let audit = transaction.auditLog, !audit.isEmpty {
                    Section("Audit History") {
                        Text(audit)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                
                Section {
                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        Label("Delete Statement Entry", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("Edit Statement Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveChanges()
                    }
                    .bold()
                    .disabled(!canSave)
                }
            }
            .onAppear {
                txType = transaction.transactionType
                let targetTxID = transaction.id
                var incDesc = FetchDescriptor<PassiveIncomeEntry>(predicate: #Predicate { $0.linkedBankTransactionId == targetTxID })
                incDesc.fetchLimit = 1
                let fetchedInc = (try? modelContext.fetch(incDesc))?.first
                linkedIncome = fetchedInc

                var fdIntDesc = FetchDescriptor<FDInterestTransaction>(predicate: #Predicate { $0.linkedBankTransactionId == targetTxID })
                fdIntDesc.fetchLimit = 1
                let fetchedFDInt = (try? modelContext.fetch(fdIntDesc))?.first
                linkedFDInterest = fetchedFDInt

                if let inc = fetchedInc {
                    amountStr = "\(inc.grossAmount)"
                    tdsStr = "\(inc.tdsAmount)"
                } else if let fdInt = fetchedFDInt {
                    amountStr = "\(fdInt.grossInterest)"
                    tdsStr = "\(fdInt.tdsAmount)"
                } else {
                    amountStr = "\(transaction.amount)"
                    tdsStr = "0"
                }
                date = transaction.transactionDate
                descriptionText = transaction.txDescription
                referenceNumber = transaction.referenceNumber ?? ""
                notes = transaction.notes ?? ""
                entrySide = transaction.entrySide
                try? BankingService.seedDefaultExpenseCategoriesIfNeeded(in: modelContext)
                if let groupID = transaction.transferGroupId {
                    var peerDesc = FetchDescriptor<BankTransaction>(
                        predicate: #Predicate { $0.transferGroupId == groupID && $0.id != targetTxID }
                    )
                    peerDesc.fetchLimit = 1
                    let peer = (try? modelContext.fetch(peerDesc))?.first
                    existingPeerTransaction = peer
                    isTransferMode = true
                    isTransferOut = (transaction.transactionType == .bankTransferOut || transaction.entrySide == .debit)
                    if let peerAcc = peer?.account {
                        selectedCounterpartyAccount = peerAcc
                    } else if let cpId = transaction.counterpartyAccountId {
                        selectedCounterpartyAccount = otherAccounts.first { $0.id == cpId }
                    }
                } else {
                    existingPeerTransaction = nil
                    isTransferMode = false
                    isTransferOut = (transaction.entrySide == .debit)
                    if let cpId = transaction.counterpartyAccountId {
                        selectedCounterpartyAccount = otherAccounts.first { $0.id == cpId }
                    } else {
                        selectedCounterpartyAccount = BankStatementImportEngine.inferCounterpartyAccount(
                            description: transaction.txDescription,
                            notes: transaction.notes,
                            currentAccountId: transaction.account?.id,
                            otherAccounts: otherAccounts
                        ) ?? otherAccounts.first
                    }
                }
                var expDesc: FetchDescriptor<ExpenseEntry>
                if let expId = transaction.linkedExpenseId {
                    expDesc = FetchDescriptor<ExpenseEntry>(predicate: #Predicate { $0.id == expId || $0.linkedBankTransactionId == targetTxID })
                } else {
                    expDesc = FetchDescriptor<ExpenseEntry>(predicate: #Predicate { $0.linkedBankTransactionId == targetTxID })
                }
                expDesc.fetchLimit = 1
                if let exp = (try? modelContext.fetch(expDesc))?.first {
                    linkAsExpense = true
                    selectedExpenseCategory = exp.expenseCategory
                    expenseMerchant = exp.merchant ?? ""
                } else {
                    linkAsExpense = false
                    selectedExpenseCategory = activeExpenseCategories.first
                }
            }
            .onChange(of: isTransferMode) { _, enabled in
                guard !isTypeLocked else { return }
                if enabled {
                    isTransferOut = (entrySide == .debit || txType == .bankTransferOut)
                    txType = isTransferOut ? .bankTransferOut : .bankTransferIn
                    entrySide = isTransferOut ? .debit : .credit
                    linkAsExpense = false
                    if selectedCounterpartyAccount == nil {
                        selectedCounterpartyAccount = BankStatementImportEngine.inferCounterpartyAccount(
                            description: descriptionText,
                            notes: notes,
                            currentAccountId: transaction.account?.id,
                            otherAccounts: otherAccounts
                        ) ?? otherAccounts.first
                    }
                    if transaction.transferGroupId == nil && selectedExistingPeerToLink == nil {
                        selectedExistingPeerToLink = matchingUnlinkedPeers.first
                    }
                } else {
                    selectedExistingPeerToLink = nil
                    if txType == .bankTransferOut {
                        txType = .withdrawal
                        entrySide = .debit
                    } else if txType == .bankTransferIn {
                        txType = .deposit
                        entrySide = .credit
                    }
                }
            }
            .onChange(of: isTransferOut) { _, out in
                guard isTransferMode else { return }
                txType = out ? .bankTransferOut : .bankTransferIn
                entrySide = out ? .debit : .credit
                selectedExistingPeerToLink = transaction.transferGroupId == nil ? matchingUnlinkedPeers.first : nil
            }
            .onChange(of: selectedCounterpartyAccount?.id) { _, _ in
                selectedExistingPeerToLink = (isTransferMode && transaction.transferGroupId == nil) ? matchingUnlinkedPeers.first : nil
            }
            .onChange(of: txType) { oldVal, newVal in
                guard !isTypeLocked else { return }
                if newVal != .adjustment {
                    entrySide = newVal.defaultSide
                }
                if !isEligibleForExpenseLinking {
                    linkAsExpense = false
                }
                if descriptionText.trimmingCharacters(in: .whitespacesAndNewlines) == oldVal.rawValue {
                    descriptionText = newVal.rawValue
                }
                if !isTransferMode && newVal.isTransfer && !otherAccounts.isEmpty {
                    isTransferOut = (newVal == .bankTransferOut)
                }
            }
            .confirmationDialog("Delete Statement Entry?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
                Button("Delete Entry", role: .destructive) {
                    deleteEntry()
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text(deleteConfirmationMessage)
            }
            .alert("Statement Error", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
    
    private var isValidAmount: Bool {
        guard let amt = Decimal(string: amountStr.trimmingCharacters(in: .whitespaces)) else { return false }
        if txType == .fdRenewal {
            return amt >= 0
        }
        return amt > 0
    }

    private var canSave: Bool {
        guard isValidAmount else { return false }
        if isTransferMode {
            guard let cp = selectedCounterpartyAccount, cp.id != transaction.account?.id else { return false }
        }
        return true
    }
    
    private func saveChanges() {
        guard let amt = Decimal(string: amountStr.trimmingCharacters(in: .whitespaces)) else { return }
        let tds = showsTDSField
            ? (Decimal(string: tdsStr.trimmingCharacters(in: .whitespaces)) ?? Decimal.zero)
            : nil
        let targetType: BankTransactionType = isTransferMode
            ? (isTransferOut ? .bankTransferOut : .bankTransferIn)
            : txType
        let updatedType: BankTransactionType? = isTypeLocked ? nil : targetType
        let updatedSide: LedgerEntrySide? = isTypeLocked
            ? nil
            : (targetType == .adjustment ? entrySide : targetType.defaultSide)
        do {
            try BankingService.updateBankTransaction(
                transaction,
                amount: amt,
                date: date,
                description: descriptionText,
                referenceNumber: referenceNumber.isEmpty ? nil : referenceNumber,
                notes: notes.isEmpty ? nil : notes,
                transactionType: updatedType,
                entrySide: updatedSide,
                tdsAmount: tds,
                in: modelContext
            )

            if !isTypeLocked {
                if isTransferMode, let cp = selectedCounterpartyAccount {
                    try BankingService.applyTransferLinkage(
                        for: transaction,
                        counterparty: cp,
                        isTransferOut: isTransferOut,
                        existingUnlinkedPeer: transaction.transferGroupId == nil ? selectedExistingPeerToLink : nil,
                        in: modelContext
                    )
                } else if transaction.transferGroupId != nil {
                    try BankingService.unlinkTransferRelationship(
                        for: transaction,
                        deleteCounterpartyEntry: deletePeerWhenUnlinking,
                        in: modelContext
                    )
                }
            }

            if isEligibleForExpenseLinking {
                try BankingService.setExpenseLink(
                    for: transaction,
                    linkAsExpense: linkAsExpense,
                    expenseCategory: selectedExpenseCategory,
                    merchant: expenseMerchant.isEmpty ? nil : expenseMerchant,
                    in: modelContext
                )
            } else if transaction.linkedExpenseId != nil {
                try BankingService.setExpenseLink(
                    for: transaction,
                    linkAsExpense: false,
                    expenseCategory: nil,
                    in: modelContext
                )
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    
    private func deleteEntry() {
        do {
            try BankingService.deleteBankTransaction(transaction, in: modelContext)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
