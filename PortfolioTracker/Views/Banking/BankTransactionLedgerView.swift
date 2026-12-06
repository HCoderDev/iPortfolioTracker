//
//  BankTransactionLedgerView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct BankTransactionLedgerView: View {
    @Environment(\.modelContext) private var modelContext
    let accounts: [BankAccount]
    let transactions: [BankTransaction]
    
    @State private var selectedAccountId: UUID? = nil
    @State private var selectedType: BankTransactionType? = nil
    @State private var searchText = ""
    @State private var transactionToEdit: BankTransaction?
    @State private var transactionToDelete: BankTransaction?
    @State private var alertMessage: String?
    
    private var filteredTransactions: [BankTransaction] {
        transactions.filter { tx in
            if let accId = selectedAccountId, tx.account?.id != accId { return false }
            if let t = selectedType, tx.transactionType != t { return false }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                let matchDesc = tx.txDescription.lowercased().contains(q)
                let matchAcc = tx.account?.displayTitle.lowercased().contains(q) ?? false
                let matchRef = tx.referenceNumber?.lowercased().contains(q) ?? false
                let matchFD = tx.linkedFDNameSnapshot?.lowercased().contains(q) ?? false
                if !matchDesc && !matchAcc && !matchRef && !matchFD { return false }
            }
            return true
        }.sorted {
            if $0.transactionDate == $1.transactionDate {
                return $0.createdAt > $1.createdAt
            }
            return $0.transactionDate > $1.transactionDate
        }
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 10) {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Search description, account, FD, ref #...", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.subheadline)
                    }
                    .padding(10)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    
                    HStack {
                        Picker("Account", selection: $selectedAccountId) {
                            Text("All Accounts").tag(nil as UUID?)
                            ForEach(accounts) { acc in
                                Text(acc.displayTitle).tag(acc.id as UUID?)
                            }
                        }
                        .pickerStyle(.menu)
                        
                        Spacer()
                        
                        Picker("Type", selection: $selectedType) {
                            Text("All Types").tag(nil as BankTransactionType?)
                            ForEach(BankTransactionType.allCases) { t in
                                Text(t.rawValue).tag(t as BankTransactionType?)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                }
                .modifier(AppTheme.cardStyle())
                
                if filteredTransactions.isEmpty {
                    ContentUnavailableView(
                        "No Banking Transactions",
                        systemImage: "list.bullet.rectangle.portrait",
                        description: Text("Deposits, withdrawals, transfers, interest credits, and FD movements appear here.")
                    )
                    .padding(.top, 30)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Ledger Entries (\(filteredTransactions.count))")
                            .font(.headline)
                        Divider()
                        ForEach(filteredTransactions) { tx in
                            VStack(alignment: .leading, spacing: 2) {
                                if let accTitle = tx.account?.displayTitle {
                                    Text(accTitle)
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(AppTheme.accent)
                                }
                                BankTransactionRow(
                                    tx: tx,
                                    onEdit: { transactionToEdit = tx },
                                    onDelete: { transactionToDelete = tx }
                                )
                            }
                            Divider()
                        }
                    }
                    .modifier(AppTheme.cardStyle())
                }
            }
            .padding(16)
        }
        .sheet(item: $transactionToEdit) { tx in
            EditBankTransactionSheet(transaction: tx)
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
                        alertMessage = error.localizedDescription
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
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK") { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }
}
