//
//  EditBankTransactionSheet.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct EditBankTransactionSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var passiveEntries: [PassiveIncomeEntry]
    @Query private var fdInterestEntries: [FDInterestTransaction]
    @Query(sort: \ExpenseCategory.name) private var expenseCategories: [ExpenseCategory]
    @Query private var expenses: [ExpenseEntry]
    
    let transaction: BankTransaction
    
    @State private var amountStr = ""
    @State private var tdsStr = ""
    @State private var date = Date()
    @State private var descriptionText = ""
    @State private var referenceNumber = ""
    @State private var notes = ""
    @State private var entrySide: LedgerEntrySide = .credit
    @State private var linkAsExpense = false
    @State private var selectedExpenseCategory: ExpenseCategory?
    @State private var expenseMerchant = ""
    @State private var showDeleteConfirmation = false
    @State private var errorMessage: String?
    
    private var activeExpenseCategories: [ExpenseCategory] {
        expenseCategories.filter { !$0.isArchived }
    }
    
    private var isEligibleForExpenseLinking: Bool {
        if transaction.transactionType == .adjustment {
            return entrySide == .debit
        }
        return transaction.transactionType.canLinkAsExpense
    }
    
    private var linkedIncome: PassiveIncomeEntry? {
        passiveEntries.first { $0.linkedBankTransactionId == transaction.id }
    }
    
    private var linkedFDInterest: FDInterestTransaction? {
        fdInterestEntries.first { $0.linkedBankTransactionId == transaction.id }
    }
    
    private var isInterestLinked: Bool {
        linkedIncome != nil || linkedFDInterest != nil
    }
    
    private var isTransfer: Bool {
        transaction.transferGroupId != nil
    }
    
    private var deleteConfirmationMessage: String {
        if isTransfer {
            return "This is an inter-account transfer. Deleting it will remove BOTH the debit and credit entries across the linked accounts and recalculate both balances."
        }
        if isInterestLinked {
            return "Deleting this interest entry will also remove the linked Passive Income / FD Interest record and recalculate the account balance."
        }
        if transaction.transactionType == .openingBalance {
            return "Deleting the Opening Balance entry will reset the account's opening balance to ₹0.00 and recalculate the current balance."
        }
        return "Are you sure you want to delete this statement entry? The account balance will be recalculated automatically."
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Statement Entry Info") {
                    LabeledContent("Account", value: transaction.account?.displayTitle ?? "—")
                    LabeledContent("Type", value: transaction.transactionType.rawValue)
                    if isTransfer {
                        Label("Paired transfer: edits to amount/date sync to the counterparty account.", systemImage: "arrow.left.arrow.right")
                            .font(.caption)
                            .foregroundStyle(AppTheme.accent)
                    }
                    if isInterestLinked {
                        Label("Linked to Passive Income: edits sync gross interest, TDS, and net credit.", systemImage: "indianrupeesign.circle")
                            .font(.caption)
                            .foregroundStyle(AppTheme.profit)
                    }
                }
                
                Section("Edit Details") {
                    if transaction.transactionType == .adjustment {
                        Picker("Direction", selection: $entrySide) {
                            Text("Credit (+ Balance)").tag(LedgerEntrySide.credit)
                            Text("Debit (- Balance)").tag(LedgerEntrySide.debit)
                        }
                        .pickerStyle(.segmented)
                    }
                    
                    TextField(isInterestLinked ? "Gross Interest Amount (₹)" : "Amount (₹)", text: $amountStr)
                        .keyboardType(.decimalPad)
                    
                    if isInterestLinked {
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
                    .disabled(!isValidAmount)
                }
            }
            .onAppear {
                if let inc = linkedIncome {
                    amountStr = "\(inc.grossAmount)"
                    tdsStr = "\(inc.tdsAmount)"
                } else if let fdInt = linkedFDInterest {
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
                if let exp = expenses.first(where: { $0.id == transaction.linkedExpenseId || $0.linkedBankTransactionId == transaction.id }) {
                    linkAsExpense = true
                    selectedExpenseCategory = exp.expenseCategory
                    expenseMerchant = exp.merchant ?? ""
                } else {
                    linkAsExpense = false
                    selectedExpenseCategory = activeExpenseCategories.first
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
        if transaction.transactionType == .fdRenewal {
            return amt >= 0
        }
        return amt > 0
    }
    
    private func saveChanges() {
        guard let amt = Decimal(string: amountStr.trimmingCharacters(in: .whitespaces)) else { return }
        let tds = isInterestLinked
            ? (Decimal(string: tdsStr.trimmingCharacters(in: .whitespaces)) ?? Decimal.zero)
            : nil
        do {
            try BankingService.updateBankTransaction(
                transaction,
                amount: amt,
                date: date,
                description: descriptionText,
                referenceNumber: referenceNumber.isEmpty ? nil : referenceNumber,
                notes: notes.isEmpty ? nil : notes,
                entrySide: transaction.transactionType == .adjustment ? entrySide : nil,
                tdsAmount: tds,
                in: modelContext
            )
            if isEligibleForExpenseLinking {
                try BankingService.setExpenseLink(
                    for: transaction,
                    linkAsExpense: linkAsExpense,
                    expenseCategory: selectedExpenseCategory,
                    merchant: expenseMerchant.isEmpty ? nil : expenseMerchant,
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
