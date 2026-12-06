//
//  CreditCardViews.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

// MARK: - Credit Cards List View

struct CreditCardsListView: View {
    let accounts: [BankAccount]
    let creditCards: [CreditCard]
    
    @State private var showCreateCard = false
    @State private var cardToPay: CreditCard?
    @State private var cardForSpend: CreditCard?
    
    private var totalOutstanding: Decimal {
        BankingPortfolioIntegration.totalCreditCardOutstanding(cards: creditCards)
    }
    
    private var totalLimit: Decimal {
        creditCards.filter { $0.status != .closed }.reduce(Decimal.zero) { $0 + $1.creditLimit }
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("CREDIT CARDS SUMMARY")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.indigo)
                            Text("Total Dues: \(totalOutstanding.formattedINR())")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(totalOutstanding > 0 ? AppTheme.loss : AppTheme.profit)
                        }
                        Spacer()
                        Button {
                            showCreateCard = true
                        } label: {
                            Label("Add Card", systemImage: "plus.circle.fill")
                                .font(.caption.weight(.bold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.indigo)
                        .controlSize(.small)
                        .disabled(accounts.filter { !$0.isCashInHand && $0.status != .archived }.isEmpty)
                    }
                    Divider()
                    HStack {
                        Text("Combined Credit Limit: \(totalLimit.formattedINR())")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("Available: \(max(Decimal.zero, totalLimit - totalOutstanding).formattedINR())")
                            .font(.caption.weight(.semibold))
                    }
                }
                .modifier(AppTheme.cardStyle())
                
                if creditCards.isEmpty {
                    ContentUnavailableView(
                        "No Credit Cards",
                        systemImage: "creditcard",
                        description: Text("Add a credit card under any bank account to track upper limits, spends, expenses, and bill payments.")
                    )
                    .padding(.top, 30)
                } else {
                    ForEach(creditCards.sorted(by: { $0.cardName < $1.cardName })) { card in
                        VStack(alignment: .leading, spacing: 10) {
                            NavigationLink(destination: CreditCardDetailView(creditCard: card)) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(card.bankAccount?.displayTitle ?? "Bank")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(AppTheme.accent)
                                        Text(card.displayTitle)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(card.currentOutstanding.formattedINR())
                                            .font(.headline.weight(.bold))
                                            .monospacedDigit()
                                            .foregroundStyle(card.currentOutstanding > 0 ? AppTheme.loss : AppTheme.profit)
                                        Text("of \(card.creditLimit.formattedINR())")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            
                            ProgressView(value: card.utilizationPercent / 100.0)
                                .tint(card.utilizationPercent > 75 ? AppTheme.loss : .indigo)
                            
                            HStack(spacing: 10) {
                                Button {
                                    cardForSpend = card
                                } label: {
                                    Label("Add Tx", systemImage: "cart.badge.plus")
                                        .font(.caption2.weight(.bold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                
                                if card.currentOutstanding > 0 {
                                    Button {
                                        cardToPay = card
                                    } label: {
                                        Label("Pay Bill", systemImage: "checkmark.seal.fill")
                                            .font(.caption2.weight(.bold))
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(AppTheme.profit)
                                    .controlSize(.small)
                                }
                                Spacer()
                                Text("Avail: \(card.availableCredit.formattedINR())")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .modifier(AppTheme.cardStyle())
                    }
                }
            }
            .padding(16)
        }
        .sheet(isPresented: $showCreateCard) {
            CreateCreditCardSheet(preselectedAccount: accounts.first(where: { !$0.isCashInHand && $0.status != .archived }))
        }
        .sheet(item: $cardForSpend) { card in
            CreditCardTransactionSheet(card: card)
        }
        .sheet(item: $cardToPay) { card in
            PayCreditCardBillSheet(card: card, preselectedBankAccount: card.bankAccount)
        }
    }
}

// MARK: - Credit Card Detail View

struct CreditCardDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \BankAccount.nickname) private var allAccounts: [BankAccount]
    
    let creditCard: CreditCard
    
    @State private var showAddTx = false
    @State private var showPayBill = false
    @State private var showEditCard = false
    @State private var txToEdit: CreditCardTransaction?
    @State private var txToDelete: CreditCardTransaction?
    @State private var alertMessage: String?
    
    private var sortedTransactions: [CreditCardTransaction] {
        creditCard.transactions.sorted {
            if $0.transactionDate == $1.transactionDate {
                return $0.createdAt > $1.createdAt
            }
            return $0.transactionDate > $1.transactionDate
        }
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                // Hero Credit Card Summary
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(creditCard.bankAccount?.displayTitle ?? "Bank Credit Card")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white.opacity(0.8))
                            Text(creditCard.displayTitle)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.white)
                        }
                        Spacer()
                        Text(creditCard.status.rawValue)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.2))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("OUTSTANDING DUES")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.75))
                            Text(creditCard.currentOutstanding.formattedINR())
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("AVAILABLE LIMIT")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.75))
                            Text(creditCard.availableCredit.formattedINR())
                                .font(.headline.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                        }
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: creditCard.utilizationPercent / 100.0)
                            .tint(.white)
                        HStack {
                            Text("Upper Limit: \(creditCard.creditLimit.formattedINR())")
                            Spacer()
                            Text("Utilization: \(creditCard.utilizationPercent.formatted1)%")
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    }
                }
                .padding(18)
                .background(RoundedRectangle(cornerRadius: 18).fill(AppTheme.heroGradient))
                
                // Actions Row
                HStack(spacing: 10) {
                    Button {
                        showAddTx = true
                    } label: {
                        Label("Add Transaction", systemImage: "cart.badge.plus")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.accent)
                    
                    Button {
                        showPayBill = true
                    } label: {
                        Label("Pay Bill", systemImage: "checkmark.seal.fill")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.profit)
                }
                
                // Billing Details
                VStack(alignment: .leading, spacing: 8) {
                    Text("Card Details")
                        .font(.headline)
                    Divider()
                    detailRow("Linked Bank", creditCard.bankAccount?.displayTitle ?? "—")
                    detailRow("Upper Credit Limit", creditCard.creditLimit.formattedINR())
                    detailRow("Statement Day", "Day \(creditCard.billingCycleDay) of month")
                    detailRow("Payment Due Day", "Day \(creditCard.paymentDueDay) of month")
                    if creditCard.openingOutstanding > 0 {
                        detailRow("Opening Outstanding", creditCard.openingOutstanding.formattedINR())
                    }
                    if let notes = creditCard.notes, !notes.isEmpty {
                        detailRow("Notes", notes)
                    }
                }
                .modifier(AppTheme.cardStyle())
                
                // Transactions Statement
                VStack(alignment: .leading, spacing: 10) {
                    Text("Card Transactions (\(sortedTransactions.count))")
                        .font(.headline)
                    Divider()
                    if sortedTransactions.isEmpty {
                        Text("No card transactions recorded yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(sortedTransactions) { tx in
                            HStack(spacing: 10) {
                                Image(systemName: tx.transactionType.icon)
                                    .font(.subheadline)
                                    .foregroundStyle(tx.transactionType.outstandingSign > 0 ? AppTheme.loss : AppTheme.profit)
                                    .frame(width: 28, height: 28)
                                    .background((tx.transactionType.outstandingSign > 0 ? AppTheme.loss : AppTheme.profit).opacity(0.12))
                                    .clipShape(Circle())
                                
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(tx.txDescription)
                                            .font(.subheadline.weight(.medium))
                                        if tx.isMarkedAsExpense {
                                            Text("EXPENSE")
                                                .font(.system(size: 8, weight: .bold))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(AppTheme.warning.opacity(0.18))
                                                .foregroundStyle(AppTheme.warning)
                                                .clipShape(Capsule())
                                        }
                                    }
                                    Text("\(tx.transactionDate.formatted(date: .abbreviated, time: .omitted)) · \(tx.transactionType.rawValue)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                
                                Spacer()
                                
                                Text("\(tx.transactionType.outstandingSign > 0 ? "+" : "-")\(tx.amount.formattedINR())")
                                    .font(.subheadline.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(tx.transactionType.outstandingSign > 0 ? AppTheme.loss : AppTheme.profit)
                                
                                Menu {
                                    Button { txToEdit = tx } label: {
                                        Label("Edit Transaction", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) { txToDelete = tx } label: {
                                        Label("Delete Transaction", systemImage: "trash")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                            .onTapGesture { txToEdit = tx }
                            Divider()
                        }
                    }
                }
                .modifier(AppTheme.cardStyle())
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(creditCard.cardName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showEditCard = true } label: {
                    Image(systemName: "pencil")
                }
            }
        }
        .sheet(isPresented: $showAddTx) {
            CreditCardTransactionSheet(card: creditCard)
        }
        .sheet(isPresented: $showPayBill) {
            PayCreditCardBillSheet(card: creditCard, preselectedBankAccount: creditCard.bankAccount)
        }
        .sheet(isPresented: $showEditCard) {
            CreateCreditCardSheet(preselectedAccount: creditCard.bankAccount, cardToEdit: creditCard)
        }
        .sheet(item: $txToEdit) { tx in
            EditCreditCardTransactionSheet(transaction: tx)
        }
        .confirmationDialog(
            "Delete Card Transaction?",
            isPresented: Binding(get: { txToDelete != nil }, set: { if !$0 { txToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let tx = txToDelete {
                    do {
                        try BankingService.deleteCreditCardTransaction(tx, in: modelContext)
                    } catch {
                        alertMessage = error.localizedDescription
                    }
                    txToDelete = nil
                }
            }
            Button("Cancel", role: .cancel) { txToDelete = nil }
        } message: {
            Text("This deletes the card transaction and any linked expense or paired bank bill payment.")
        }
        .alert("Credit Card", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("OK") { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }
    
    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.caption.weight(.semibold))
        }
    }
}

// MARK: - Create / Edit Credit Card Sheet

struct CreateCreditCardSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \BankAccount.nickname) private var allAccounts: [BankAccount]
    
    let preselectedAccount: BankAccount?
    var cardToEdit: CreditCard? = nil
    
    @State private var selectedAccount: BankAccount?
    @State private var cardName = ""
    @State private var lastFour = ""
    @State private var limitStr = ""
    @State private var openingOutstandingStr = "0"
    @State private var billingDay = 15
    @State private var dueDay = 5
    @State private var status: CreditCardStatus = .active
    @State private var notes = ""
    @State private var errorMessage: String?
    
    private var eligibleBankAccounts: [BankAccount] {
        allAccounts.filter { !$0.isCashInHand && $0.status != .archived }
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Bank & Card Details") {
                    Picker("Linked Bank Account", selection: $selectedAccount) {
                        Text("Select Bank...").tag(nil as BankAccount?)
                        ForEach(eligibleBankAccounts) { acc in
                            Text(acc.displayTitle).tag(acc as BankAccount?)
                        }
                    }
                    TextField("Card Name (e.g. HDFC Millennia)", text: $cardName)
                    TextField("Last 4 Digits (Optional)", text: $lastFour)
                        .keyboardType(.numberPad)
                }
                
                Section("Limit & Billing Cycle") {
                    TextField("Upper Credit Limit (₹)", text: $limitStr)
                        .keyboardType(.decimalPad)
                    if cardToEdit == nil {
                        TextField("Opening Outstanding (Optional, ₹)", text: $openingOutstandingStr)
                            .keyboardType(.decimalPad)
                    } else {
                        Picker("Card Status", selection: $status) {
                            ForEach(CreditCardStatus.allCases) { st in
                                Text(st.rawValue).tag(st)
                            }
                        }
                    }
                    Stepper("Statement Day: \(billingDay)", value: $billingDay, in: 1...28)
                    Stepper("Payment Due Day: \(dueDay)", value: $dueDay, in: 1...28)
                }
                
                Section("Notes") {
                    TextField("Optional notes", text: $notes)
                }
            }
            .navigationTitle(cardToEdit == nil ? "Add Credit Card" : "Edit Credit Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .bold()
                        .disabled(selectedAccount == nil || cardName.trimmingCharacters(in: .whitespaces).isEmpty || (Decimal(string: limitStr) ?? 0) <= 0)
                }
            }
            .onAppear {
                if let card = cardToEdit {
                    selectedAccount = card.bankAccount
                    cardName = card.cardName
                    lastFour = card.lastFourDigits ?? ""
                    limitStr = "\(card.creditLimit)"
                    billingDay = card.billingCycleDay
                    dueDay = card.paymentDueDay
                    status = card.status
                    notes = card.notes ?? ""
                } else {
                    selectedAccount = preselectedAccount ?? eligibleBankAccounts.first
                }
            }
            .alert("Credit Card Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
    
    private func save() {
        guard let bank = selectedAccount,
              let limit = Decimal(string: limitStr.trimmingCharacters(in: .whitespaces)),
              limit > 0 else { return }
        do {
            if let card = cardToEdit {
                card.bankAccount = bank
                card.cardName = cardName.trimmingCharacters(in: .whitespacesAndNewlines)
                card.lastFourDigits = lastFour.isEmpty ? nil : String(lastFour.prefix(4))
                card.creditLimit = limit
                card.billingCycleDay = billingDay
                card.paymentDueDay = dueDay
                card.status = status
                card.notes = notes.isEmpty ? nil : notes
                card.updatedAt = Date()
                try modelContext.save()
            } else {
                let openOut = Decimal(string: openingOutstandingStr.trimmingCharacters(in: .whitespaces)) ?? Decimal.zero
                _ = try BankingService.createCreditCard(
                    bankAccount: bank,
                    cardName: cardName,
                    lastFourDigits: lastFour.isEmpty ? nil : String(lastFour.prefix(4)),
                    creditLimit: limit,
                    openingOutstanding: openOut,
                    billingCycleDay: billingDay,
                    paymentDueDay: dueDay,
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

// MARK: - Credit Card Transaction Sheet

struct CreditCardTransactionSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ExpenseCategory.name) private var expenseCategories: [ExpenseCategory]
    
    let card: CreditCard
    
    @State private var txType: CreditCardTransactionType = .purchase
    @State private var amountStr = ""
    @State private var date = Date()
    @State private var merchant = ""
    @State private var descriptionText = ""
    @State private var markAsExpense = true
    @State private var selectedExpenseCategory: ExpenseCategory?
    @State private var referenceNumber = ""
    @State private var notes = ""
    @State private var errorMessage: String?
    
    private var activeExpenseCategories: [ExpenseCategory] {
        expenseCategories.filter { !$0.isArchived }
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Card Status") {
                    LabeledContent("Credit Card", value: card.displayTitle)
                    LabeledContent("Available Credit", value: card.availableCredit.formattedINR())
                }
                
                Section("Transaction Details") {
                    Picker("Type", selection: $txType) {
                        ForEach(CreditCardTransactionType.allCases.filter { $0 != .billPayment }) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    TextField("Amount (₹)", text: $amountStr)
                        .keyboardType(.decimalPad)
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                    TextField("Merchant (Optional)", text: $merchant)
                    TextField("Description", text: $descriptionText)
                    TextField("Reference # (Optional)", text: $referenceNumber)
                    TextField("Notes (Optional)", text: $notes)
                }
                
                if txType.canLinkAsExpense {
                    Section("Expense Linking (Optional)") {
                        Toggle("Mark as Expense", isOn: $markAsExpense)
                            .tint(AppTheme.warning)
                        if markAsExpense {
                            Picker("Expense Category", selection: $selectedExpenseCategory) {
                                Text("Uncategorized").tag(nil as ExpenseCategory?)
                                ForEach(activeExpenseCategories) { cat in
                                    Label(cat.name, systemImage: cat.iconName).tag(cat as ExpenseCategory?)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Card Transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .bold()
                        .disabled((Decimal(string: amountStr) ?? 0) <= 0)
                }
            }
            .onAppear {
                try? BankingService.seedDefaultExpenseCategoriesIfNeeded(in: modelContext)
                if selectedExpenseCategory == nil {
                    selectedExpenseCategory = activeExpenseCategories.first
                }
            }
            .alert("Card Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
    
    private func save() {
        guard let amt = Decimal(string: amountStr.trimmingCharacters(in: .whitespaces)), amt > 0 else { return }
        do {
            _ = try BankingService.recordCreditCardTransaction(
                card: card,
                type: txType,
                amount: amt,
                date: date,
                description: descriptionText,
                merchant: merchant.isEmpty ? nil : merchant,
                markAsExpense: txType.canLinkAsExpense && markAsExpense,
                expenseCategory: selectedExpenseCategory,
                referenceNumber: referenceNumber.isEmpty ? nil : referenceNumber,
                notes: notes.isEmpty ? nil : notes,
                in: modelContext
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Pay Credit Card Bill Sheet

struct PayCreditCardBillSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \BankAccount.nickname) private var allAccounts: [BankAccount]
    
    let card: CreditCard
    let preselectedBankAccount: BankAccount?
    
    @State private var selectedBankAccount: BankAccount?
    @State private var amountStr = ""
    @State private var date = Date()
    @State private var reference = ""
    @State private var notes = ""
    @State private var errorMessage: String?
    
    private var bankAccounts: [BankAccount] {
        allAccounts.filter { !$0.isCashInHand && $0.status != .archived }
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Credit Card") {
                    LabeledContent("Card", value: card.displayTitle)
                    LabeledContent("Current Outstanding", value: card.currentOutstanding.formattedINR())
                }
                
                Section("Payment Details") {
                    Picker("Pay From Bank Account", selection: $selectedBankAccount) {
                        Text("Select Bank...").tag(nil as BankAccount?)
                        ForEach(bankAccounts) { acc in
                            Text("\(acc.displayTitle) (\(acc.currentBalance.formattedINR()))").tag(acc as BankAccount?)
                        }
                    }
                    TextField("Payment Amount (₹)", text: $amountStr)
                        .keyboardType(.decimalPad)
                    DatePicker("Payment Date", selection: $date, displayedComponents: .date)
                    TextField("Reference / UTR # (Optional)", text: $reference)
                    TextField("Notes (Optional)", text: $notes)
                }
                
                Section {
                    Label("Paying a credit card bill settles your card dues from your bank balance and is NOT counted again as an expense.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Pay Credit Card Bill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Pay Bill") { pay() }
                        .bold()
                        .disabled(selectedBankAccount == nil || (Decimal(string: amountStr) ?? 0) <= 0)
                }
            }
            .onAppear {
                selectedBankAccount = preselectedBankAccount ?? bankAccounts.first
                if card.currentOutstanding > 0 {
                    amountStr = "\(card.currentOutstanding)"
                }
            }
            .alert("Bill Payment Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
    
    private func pay() {
        guard let bank = selectedBankAccount,
              let amt = Decimal(string: amountStr.trimmingCharacters(in: .whitespaces)),
              amt > 0 else { return }
        do {
            _ = try BankingService.payCreditCardBill(
                card: card,
                fromBankAccount: bank,
                amount: amt,
                date: date,
                referenceNumber: reference.isEmpty ? nil : reference,
                notes: notes.isEmpty ? nil : notes,
                in: modelContext
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Edit Credit Card Transaction Sheet

struct EditCreditCardTransactionSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ExpenseCategory.name) private var expenseCategories: [ExpenseCategory]
    @Query private var expenses: [ExpenseEntry]
    
    let transaction: CreditCardTransaction
    
    @State private var amountStr = ""
    @State private var date = Date()
    @State private var descriptionText = ""
    @State private var merchant = ""
    @State private var markAsExpense = false
    @State private var selectedExpenseCategory: ExpenseCategory?
    @State private var referenceNumber = ""
    @State private var notes = ""
    @State private var showDeleteConfirmation = false
    @State private var errorMessage: String?
    
    private var activeCategories: [ExpenseCategory] {
        expenseCategories.filter { !$0.isArchived }
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Transaction Info") {
                    LabeledContent("Card", value: transaction.creditCard?.displayTitle ?? "—")
                    LabeledContent("Type", value: transaction.transactionType.rawValue)
                }
                Section("Edit Details") {
                    TextField("Amount (₹)", text: $amountStr)
                        .keyboardType(.decimalPad)
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                    TextField("Merchant", text: $merchant)
                    TextField("Description", text: $descriptionText)
                    TextField("Reference #", text: $referenceNumber)
                    TextField("Notes", text: $notes)
                }
                if transaction.transactionType.canLinkAsExpense {
                    Section("Expense Linking") {
                        Toggle("Mark as Expense", isOn: $markAsExpense)
                            .tint(AppTheme.warning)
                        if markAsExpense {
                            Picker("Expense Category", selection: $selectedExpenseCategory) {
                                Text("Uncategorized").tag(nil as ExpenseCategory?)
                                ForEach(activeCategories) { cat in
                                    Label(cat.name, systemImage: cat.iconName).tag(cat as ExpenseCategory?)
                                }
                            }
                        }
                    }
                }
                Section {
                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        Label("Delete Card Transaction", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("Edit Card Transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .bold()
                        .disabled((Decimal(string: amountStr) ?? 0) <= 0)
                }
            }
            .onAppear {
                amountStr = "\(transaction.amount)"
                date = transaction.transactionDate
                descriptionText = transaction.txDescription
                merchant = transaction.merchant ?? ""
                markAsExpense = transaction.isMarkedAsExpense
                referenceNumber = transaction.referenceNumber ?? ""
                notes = transaction.notes ?? ""
                let linkedExp = expenses.first { $0.id == transaction.linkedExpenseId || $0.linkedCreditCardTransactionId == transaction.id }
                selectedExpenseCategory = linkedExp?.expenseCategory ?? activeCategories.first
            }
            .confirmationDialog("Delete Card Transaction?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    do {
                        try BankingService.deleteCreditCardTransaction(transaction, in: modelContext)
                        dismiss()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
                Button("Cancel", role: .cancel) { }
            }
            .alert("Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
    
    private func save() {
        guard let amt = Decimal(string: amountStr.trimmingCharacters(in: .whitespaces)), amt > 0 else { return }
        do {
            try BankingService.updateCreditCardTransaction(
                transaction,
                amount: amt,
                date: date,
                description: descriptionText,
                merchant: merchant.isEmpty ? nil : merchant,
                markAsExpense: transaction.transactionType.canLinkAsExpense && markAsExpense,
                expenseCategory: selectedExpenseCategory,
                referenceNumber: referenceNumber.isEmpty ? nil : referenceNumber,
                notes: notes.isEmpty ? nil : notes,
                in: modelContext
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
