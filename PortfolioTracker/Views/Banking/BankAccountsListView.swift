//
//  BankAccountsListView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

struct BankAccountsListView: View {
    @Environment(\.modelContext) private var modelContext
    let accounts: [BankAccount]
    let fixedDeposits: [FixedDeposit]
    let passiveIncomeEntries: [PassiveIncomeEntry]
    
    @State private var showArchived = false
    @State private var searchText = ""
    @State private var showAddAccount = false
    @State private var accountToEdit: BankAccount?
    @State private var txSheetContext: BankTransactionSheetContext?
    @State private var transferSource: BankAccount?
    @State private var showTransferSheet = false
    @State private var fdCreationAccount: BankAccount?
    @State private var selectedAccountForTransactions: BankAccount?
    
    private var currentFY: String {
        BankingCalculator.indianFinancialYear(for: Date())
    }
    
    private var filteredAccounts: [BankAccount] {
        let base = accounts.filter { showArchived ? ($0.status == .archived) : ($0.status != .archived) }
        if searchText.isEmpty { return base }
        let q = searchText.lowercased()
        return base.filter {
            $0.bankName.lowercased().contains(q) ||
            $0.nickname.lowercased().contains(q) ||
            ($0.accountNumber?.lowercased().contains(q) ?? false)
        }
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Filter & Search Header
                VStack(spacing: 10) {
                    HStack {
                        Picker("Status", selection: $showArchived) {
                            Text("Active (\(accounts.filter { $0.status != .archived }.count))").tag(false)
                            Text("Archived (\(accounts.filter { $0.status == .archived }.count))").tag(true)
                        }
                        .pickerStyle(.segmented)
                        
                        Button {
                            showAddAccount = true
                        } label: {
                            Label("Add", systemImage: "plus")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(AppTheme.accent)
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Search bank, nickname, or account #...", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.subheadline)
                    }
                    .padding(10)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                
                if filteredAccounts.isEmpty {
                    ContentUnavailableView(
                        showArchived ? "No Archived Accounts" : "No Bank Accounts",
                        systemImage: "building.columns",
                        description: Text(showArchived ? "Archived accounts will appear here." : "Add SBI, HDFC, Canara, Axis, TMB or other bank accounts to begin.")
                    )
                    .padding(.top, 30)
                } else {
                    ForEach(filteredAccounts) { account in
                        BankAccountCardView(
                            account: account,
                            interestThisFY: BankingPortfolioIntegration.interestEarnedForAccount(account, entries: passiveIncomeEntries, financialYear: currentFY),
                            onAddMoney: {
                                txSheetContext = BankTransactionSheetContext(account: account, initialType: .deposit)
                            },
                            onWithdraw: {
                                txSheetContext = BankTransactionSheetContext(account: account, initialType: .withdrawal)
                            },
                            onTransfer: {
                                transferSource = account
                                showTransferSheet = true
                            },
                            onAddInterest: {
                                txSheetContext = BankTransactionSheetContext(account: account, initialType: .interestCredit)
                            },
                            onViewTransactions: {
                                selectedAccountForTransactions = account
                            },
                            onCreateFD: {
                                fdCreationAccount = account
                            },
                            onEdit: {
                                accountToEdit = account
                            }
                        )
                    }
                }
            }
            .padding(16)
        }
        .navigationDestination(item: $selectedAccountForTransactions) { account in
            BankAccountDetailView(account: account)
        }
        .sheet(isPresented: $showAddAccount) {
            BankAccountFormSheet(accountToEdit: nil)
        }
        .sheet(item: $accountToEdit) { account in
            BankAccountFormSheet(accountToEdit: account)
        }
        .sheet(item: $txSheetContext) { ctx in
            BankTransactionSheet(account: ctx.account, initialType: ctx.initialType)
        }
        .sheet(isPresented: $showTransferSheet) {
            BankTransferSheet(preselectedSource: transferSource)
        }
        .sheet(item: $fdCreationAccount) { account in
            CreateFixedDepositSheet(preselectedAccount: account)
        }
    }
}

struct BankTransactionSheetContext: Identifiable {
    let id = UUID()
    let account: BankAccount
    let initialType: BankTransactionType
}

// MARK: - Banking-Style Account Card

struct BankAccountCardView: View {
    let account: BankAccount
    let interestThisFY: Decimal
    let onAddMoney: () -> Void
    let onWithdraw: () -> Void
    let onTransfer: () -> Void
    let onAddInterest: () -> Void
    let onViewTransactions: () -> Void
    let onCreateFD: () -> Void
    let onEdit: () -> Void
    
    private var activeFDs: [FixedDeposit] {
        account.activeFixedDeposits
    }
    
    private var totalFDVal: Decimal {
        account.totalActiveFDValue
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Card Header
            NavigationLink(destination: BankAccountDetailView(account: account)) {
                HStack(alignment: .top) {
                    HStack(spacing: 12) {
                        Image(systemName: account.accountType.icon)
                            .font(.title3)
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(AppTheme.heroGradient)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(account.bankName)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(AppTheme.accent)
                                Text("· \(account.accountType.rawValue)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(account.nickname)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text(account.maskedAccountNumber)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    
                    Spacer()
                    
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(account.status.rawValue)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(account.status.color.opacity(0.15))
                            .foregroundStyle(account.status.color)
                            .clipShape(Capsule())
                        
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
            
            Divider()
            
            // Balance & Metrics Grid
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("CURRENT BALANCE")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                    Text(account.currentBalance.formattedINR())
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("INTEREST RATE")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                    Text("\(account.interestRate.doubleValue.formatted2)% p.a.")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.accent)
                }
            }
            
            HStack(spacing: 12) {
                statPill(title: "Interest This FY", value: interestThisFY.formattedINR(), color: AppTheme.profit)
                statPill(title: "Active FDs (\(activeFDs.count))", value: totalFDVal.formattedINR(), color: AppTheme.accentSecondary)
            }
            
            Divider()
            
            // Quick Actions
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if account.isCashInHand || account.accountType == .cash {
                        actionChip("Spend Cash", icon: "bag.fill", color: AppTheme.warning, action: onWithdraw)
                        actionChip("Add Cash", icon: "plus.circle.fill", color: AppTheme.profit, action: onAddMoney)
                        actionChip("Transfer", icon: "arrow.left.arrow.right.circle.fill", color: .teal, action: onTransfer)
                        actionChip("Transactions", icon: "list.bullet", color: .secondary, action: onViewTransactions)
                    } else {
                        actionChip("Add Money", icon: "plus.circle.fill", color: AppTheme.profit, action: onAddMoney)
                        actionChip("Withdraw / Spend", icon: "minus.circle.fill", color: AppTheme.loss, action: onWithdraw)
                        actionChip("Transfer", icon: "arrow.left.arrow.right.circle.fill", color: .teal, action: onTransfer)
                        actionChip("Add Interest", icon: "percent", color: AppTheme.accent, action: onAddInterest)
                        actionChip("Transactions", icon: "list.bullet", color: .secondary, action: onViewTransactions)
                        actionChip("Create FD/RD", icon: "lock.shield.fill", color: AppTheme.accentSecondary, action: onCreateFD)
                        actionChip("Edit", icon: "pencil", color: .secondary, action: onEdit)
                    }
                }
            }
        }
        .modifier(AppTheme.cardStyle())
    }
    
    private func statPill(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color(.tertiarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
    
    private func actionChip(_ title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(color)
                Text(title)
                    .font(.caption2.weight(.semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(color.opacity(0.1))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Bank Account Form Sheet (Create / Edit)

struct BankAccountFormSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Category.name) private var allCategories: [Category]
    
    let accountToEdit: BankAccount?
    var defaultCategory: Category? = nil
    
    @State private var selectedCategory: Category?
    @State private var bankName = ""
    @State private var nickname = ""
    @State private var accountNumber = ""
    @State private var accountType: BankAccountType = .savings
    @State private var ifsc = ""
    @State private var branch = ""
    @State private var accountHolder = ""
    @State private var openingBalanceStr = ""
    @State private var openingDate = Date()
    @State private var interestRateStr = "2.70"
    @State private var calcFrequency: InterestFrequency = .quarterly
    @State private var creditFrequency: InterestFrequency = .quarterly
    @State private var status: BankAccountStatus = .active
    @State private var notes = ""
    @State private var errorMessage: String?
    
    private let popularBanks = ["SBI", "HDFC", "Canara", "Axis", "TMB", "ICICI", "Kotak", "PNB"]
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Bank Institution") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(popularBanks, id: \.self) { bank in
                                Button(bank) {
                                    bankName = bank
                                }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(bankName.caseInsensitiveCompare(bank) == .orderedSame ? AppTheme.accent : Color(.tertiarySystemFill))
                                .foregroundStyle(bankName.caseInsensitiveCompare(bank) == .orderedSame ? .white : .primary)
                                .clipShape(Capsule())
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    
                    TextField("Bank Name (e.g., SBI, HDFC, Canara, Axis, TMB)", text: $bankName)
                    TextField("Account Nickname (e.g., Salary Account)", text: $nickname)
                    Picker("Account Type", selection: $accountType) {
                        ForEach(BankAccountType.allCases) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    
                    let bankCategories = allCategories.filter { $0.isBankCategory }
                    if !bankCategories.isEmpty {
                        Picker("Asset Category", selection: $selectedCategory) {
                            Text("Standalone (No Category)").tag(nil as Category?)
                            ForEach(bankCategories) { cat in
                                Text(cat.name).tag(cat as Category?)
                            }
                        }
                    }
                }
                
                Section("Account Identification (Optional)") {
                    TextField("Account Number (masked in UI)", text: $accountNumber)
                    TextField("IFSC Code", text: $ifsc)
                        .textInputAutocapitalization(.characters)
                    TextField("Branch Name", text: $branch)
                    TextField("Account Holder Name", text: $accountHolder)
                }
                
                Section("Balance & Interest Configuration") {
                    if accountToEdit == nil {
                        TextField("Opening Balance (₹)", text: $openingBalanceStr)
                            .keyboardType(.decimalPad)
                        DatePicker("Opening Balance Date", selection: $openingDate, displayedComponents: .date)
                    } else {
                        HStack {
                            Text("Calculated Balance")
                            Spacer()
                            Text(accountToEdit!.currentBalance.formattedINR())
                                .fontWeight(.bold)
                                .foregroundStyle(AppTheme.accent)
                        }
                        Picker("Account Status", selection: $status) {
                            ForEach(BankAccountStatus.allCases) { st in
                                Text(st.rawValue).tag(st)
                            }
                        }
                    }
                    
                    TextField("Savings Interest Rate (% p.a., e.g. 2.70)", text: $interestRateStr)
                        .keyboardType(.decimalPad)
                    
                    Picker("Interest Calculation Frequency", selection: $calcFrequency) {
                        ForEach(InterestFrequency.allCases) { f in
                            Text(f.rawValue).tag(f)
                        }
                    }
                    
                    Picker("Interest Credit Frequency", selection: $creditFrequency) {
                        ForEach(InterestFrequency.allCases) { f in
                            Text(f.rawValue).tag(f)
                        }
                    }
                }
                
                Section("Notes") {
                    TextField("Optional notes", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .navigationTitle(accountToEdit == nil ? "Add Bank Account" : "Edit Bank Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .bold()
                    .disabled(bankName.trimmingCharacters(in: .whitespaces).isEmpty || nickname.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let acc = accountToEdit {
                    selectedCategory = acc.category
                    bankName = acc.bankName
                    nickname = acc.nickname
                    accountNumber = acc.accountNumber ?? ""
                    accountType = acc.accountType
                    ifsc = acc.ifsc ?? ""
                    branch = acc.branch ?? ""
                    accountHolder = acc.accountHolder ?? ""
                    interestRateStr = "\(acc.interestRate)"
                    calcFrequency = acc.interestCalculationFrequency
                    creditFrequency = acc.interestCreditFrequency
                    status = acc.status
                    notes = acc.notes ?? ""
                } else {
                    selectedCategory = defaultCategory ?? allCategories.first(where: { $0.isBankCategory })
                }
            }
            .alert("Validation Error", isPresented: Binding(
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
        let rate = Decimal(string: interestRateStr.trimmingCharacters(in: .whitespaces)) ?? Decimal.zero
        do {
            if let acc = accountToEdit {
                try BankingService.updateBankAccount(
                    acc,
                    bankName: bankName,
                    nickname: nickname,
                    category: selectedCategory,
                    accountNumber: accountNumber.isEmpty ? nil : accountNumber,
                    accountType: accountType,
                    ifsc: ifsc.isEmpty ? nil : ifsc,
                    branch: branch.isEmpty ? nil : branch,
                    accountHolder: accountHolder.isEmpty ? nil : accountHolder,
                    interestRate: rate,
                    interestCalculationFrequency: calcFrequency,
                    interestCreditFrequency: creditFrequency,
                    status: status,
                    notes: notes.isEmpty ? nil : notes,
                    in: modelContext
                )
            } else {
                let openBal = Decimal(string: openingBalanceStr.trimmingCharacters(in: .whitespaces)) ?? Decimal.zero
                _ = try BankingService.createBankAccount(
                    bankName: bankName,
                    nickname: nickname,
                    category: selectedCategory,
                    accountNumber: accountNumber.isEmpty ? nil : accountNumber,
                    accountType: accountType,
                    ifsc: ifsc.isEmpty ? nil : ifsc,
                    branch: branch.isEmpty ? nil : branch,
                    accountHolder: accountHolder.isEmpty ? nil : accountHolder,
                    openingBalance: openBal,
                    openingBalanceDate: openingDate,
                    interestRate: rate,
                    interestCalculationFrequency: calcFrequency,
                    interestCreditFrequency: creditFrequency,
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

// MARK: - Bank Transaction Sheet (Deposit, Withdrawal, Interest Credit, Charges, Adjustment)

struct BankTransactionSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<ExpenseCategory> { !$0.isArchived }, sort: \ExpenseCategory.name) private var activeExpenseCategories: [ExpenseCategory]
    
    let account: BankAccount
    @State private var txType: BankTransactionType
    @State private var amountStr = ""
    @State private var tdsStr = ""
    @State private var date = Date()
    @State private var descriptionText = ""
    @State private var referenceNumber = ""
    @State private var notes = ""
    @State private var adjustmentSide: LedgerEntrySide = .credit
    @State private var withdrawToCashInHand = false
    @State private var linkAsExpense = false
    @State private var selectedExpenseCategory: ExpenseCategory?
    @State private var expenseMerchant = ""
    @State private var errorMessage: String?
    
    private var isCashAccount: Bool {
        account.isCashInHand || account.accountType == .cash
    }

    private var creditTypes: [BankTransactionType] {
        BankTransactionType.manualCreditTypes(forCashAccount: isCashAccount)
    }

    private var debitTypes: [BankTransactionType] {
        BankTransactionType.manualDebitTypes(forCashAccount: isCashAccount)
    }

    private var effectiveSide: LedgerEntrySide {
        txType == .adjustment ? adjustmentSide : txType.defaultSide
    }

    private var supportsCashToHandTransfer: Bool {
        (txType == .withdrawal || txType == .atmCashWithdrawal) && !isCashAccount
    }
    
    private var isEligibleForExpenseLinking: Bool {
        if withdrawToCashInHand { return false }
        if txType == .adjustment { return adjustmentSide == .debit }
        return txType.canLinkAsExpense
    }
    
    init(account: BankAccount, initialType: BankTransactionType = .deposit) {
        self.account = account
        let resolvedInitial = (account.isCashInHand || account.accountType == .cash) && initialType == .withdrawal
            ? .cashSpend
            : initialType
        _txType = State(initialValue: resolvedInitial)
        _linkAsExpense = State(initialValue: resolvedInitial == .cashSpend)
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    LabeledContent("Account", value: account.displayTitle)
                    LabeledContent("Current Balance", value: account.currentBalance.formattedINR())
                }
                
                Section("Transaction Details") {
                    Picker("Type", selection: $txType) {
                        Section("Credit (+ Balance)") {
                            ForEach(creditTypes) { t in
                                Label(t.rawValue, systemImage: t.icon).tag(t)
                            }
                        }
                        Section("Debit (- Balance)") {
                            ForEach(debitTypes) { t in
                                Label(t.rawValue, systemImage: t.icon).tag(t)
                            }
                        }
                        Section("Flexible") {
                            Label(BankTransactionType.adjustment.rawValue, systemImage: BankTransactionType.adjustment.icon)
                                .tag(BankTransactionType.adjustment)
                        }
                    }

                    LabeledContent("Effect on Balance") {
                        Text(effectiveSide == .credit ? "Credit (+ Balance)" : "Debit (- Balance)")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background((effectiveSide == .credit ? AppTheme.profit : AppTheme.loss).opacity(0.14))
                            .foregroundStyle(effectiveSide == .credit ? AppTheme.profit : AppTheme.loss)
                            .clipShape(Capsule())
                    }
                    
                    if txType == .adjustment {
                        Picker("Adjustment Direction", selection: $adjustmentSide) {
                            Text("Credit (+ Balance)").tag(LedgerEntrySide.credit)
                            Text("Debit (- Balance)").tag(LedgerEntrySide.debit)
                        }
                        .pickerStyle(.segmented)
                    }
                    
                    if supportsCashToHandTransfer {
                        Toggle("Cash Withdrawal (Move to Cash in Hand)", isOn: $withdrawToCashInHand)
                            .tint(AppTheme.accent)
                    }
                    
                    TextField(txType == .interestCredit ? "Gross Interest Amount (₹)" : "Amount (₹)", text: $amountStr)
                        .keyboardType(.decimalPad)
                    
                    if txType == .interestCredit {
                        TextField("TDS Deducted (Optional, ₹)", text: $tdsStr)
                            .keyboardType(.decimalPad)
                    }
                    
                    DatePicker("Transaction Date", selection: $date, displayedComponents: .date)
                    TextField("Description (Optional)", text: $descriptionText)
                    TextField("Reference / UTR # (Optional)", text: $referenceNumber)
                    TextField("Notes (Optional)", text: $notes)
                }
                
                if txType.isInvestmentFlow {
                    Section {
                        Label("Investment Outflows and Redemptions are capital movements and cannot be marked as Expense or Bank Passive Income.", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if txType.isInterestIncome && !isCashAccount {
                    Section {
                        Label("Bank Interest counts toward your Bank Passive Income & Interest Analytics.", systemImage: "indianrupeesign.circle")
                            .font(.caption)
                            .foregroundStyle(AppTheme.profit)
                    }
                } else if effectiveSide == .credit {
                    Section("Salary Classification") {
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
                        Label("Statement credit only — updates bank balance, not counted as Bank Passive Income. Salary credits count toward Monthly & Yearly Savings %.", systemImage: "briefcase.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if isEligibleForExpenseLinking {
                    Section("Link as Expense (Optional)") {
                        Toggle("Mark this debit as an Expense", isOn: $linkAsExpense)
                            .tint(AppTheme.warning)
                        if linkAsExpense {
                            Picker("Expense Category", selection: $selectedExpenseCategory) {
                                Text("Uncategorized").tag(nil as ExpenseCategory?)
                                ForEach(activeExpenseCategories) { cat in
                                    Label(cat.name, systemImage: cat.iconName).tag(cat as ExpenseCategory?)
                                }
                            }
                            TextField("Merchant / Paid To (Optional)", text: $expenseMerchant)
                        }
                    }
                }
            }
            .navigationTitle(txType.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Record") {
                        save()
                    }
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
            .onChange(of: txType) { _, newVal in
                if !newVal.canLinkAsExpense {
                    linkAsExpense = false
                }
                if newVal != .withdrawal && newVal != .atmCashWithdrawal {
                    withdrawToCashInHand = false
                }
            }
            .alert("Transaction Error", isPresented: Binding(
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
        guard let amount = Decimal(string: amountStr.trimmingCharacters(in: .whitespaces)), amount > 0 else {
            errorMessage = "Please enter a valid positive amount."
            return
        }
        do {
            if (txType == .withdrawal || txType == .atmCashWithdrawal) && withdrawToCashInHand {
                _ = try BankingService.withdrawCashToHand(
                    from: account,
                    amount: amount,
                    date: date,
                    referenceNumber: referenceNumber.isEmpty ? nil : referenceNumber,
                    notes: notes.isEmpty ? (descriptionText.isEmpty ? nil : descriptionText) : notes,
                    in: modelContext
                )
            } else if txType == .interestCredit {
                let tds = Decimal(string: tdsStr.trimmingCharacters(in: .whitespaces)) ?? Decimal.zero
                _ = try BankingService.recordSavingsInterest(
                    account: account,
                    grossInterest: amount,
                    tdsAmount: tds,
                    creditDate: date,
                    incomeType: .savingsInterest,
                    referenceNumber: referenceNumber.isEmpty ? nil : referenceNumber,
                    notes: notes.isEmpty ? (descriptionText.isEmpty ? nil : descriptionText) : notes,
                    in: modelContext
                )
            } else {
                _ = try BankingService.recordBankTransaction(
                    account: account,
                    type: txType,
                    amount: amount,
                    date: date,
                    description: descriptionText.isEmpty ? "\(txType.rawValue) – \(account.nickname)" : descriptionText,
                    referenceNumber: referenceNumber.isEmpty ? nil : referenceNumber,
                    notes: notes.isEmpty ? nil : notes,
                    entrySideOverride: txType == .adjustment ? adjustmentSide : nil,
                    expenseCategory: selectedExpenseCategory,
                    linkAsExpense: isEligibleForExpenseLinking && linkAsExpense,
                    expenseMerchant: expenseMerchant.isEmpty ? nil : expenseMerchant,
                    in: modelContext
                )
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Bank Transfer Sheet (Atomic Inter-Account Transfer)

struct BankTransferSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \BankAccount.nickname) private var allAccounts: [BankAccount]
    
    let preselectedSource: BankAccount?
    
    @State private var sourceAccount: BankAccount?
    @State private var destinationAccount: BankAccount?
    @State private var amountStr = ""
    @State private var date = Date()
    @State private var reference = ""
    @State private var notes = ""
    @State private var errorMessage: String?
    
    private var activeAccounts: [BankAccount] {
        allAccounts.filter { $0.status != .archived }
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Transfer Accounts") {
                    Picker("From Account", selection: $sourceAccount) {
                        Text("Select source...").tag(nil as BankAccount?)
                        ForEach(activeAccounts) { acc in
                            Text("\(acc.displayTitle) (\(acc.currentBalance.formattedINR()))").tag(acc as BankAccount?)
                        }
                    }
                    
                    Picker("To Account", selection: $destinationAccount) {
                        Text("Select destination...").tag(nil as BankAccount?)
                        ForEach(activeAccounts) { acc in
                            Text("\(acc.displayTitle) (\(acc.currentBalance.formattedINR()))").tag(acc as BankAccount?)
                        }
                    }
                }
                
                Section("Transfer Details") {
                    TextField("Amount (₹)", text: $amountStr)
                        .keyboardType(.decimalPad)
                    DatePicker("Transfer Date", selection: $date, displayedComponents: .date)
                    TextField("Reference / IMPS / NEFT / UPI #", text: $reference)
                    TextField("Notes (Optional)", text: $notes)
                }
                
                Section {
                    Label("Transfers between your own accounts update both balances atomically and are never counted as income or expense.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Transfer Funds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Transfer") {
                        executeTransfer()
                    }
                    .bold()
                    .disabled(sourceAccount == nil || destinationAccount == nil || (Decimal(string: amountStr) ?? 0) <= 0)
                }
            }
            .onAppear {
                if sourceAccount == nil {
                    sourceAccount = preselectedSource ?? activeAccounts.first
                }
                if destinationAccount == nil {
                    destinationAccount = activeAccounts.first(where: { $0.id != sourceAccount?.id })
                }
            }
            .alert("Transfer Error", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
    
    private func executeTransfer() {
        guard let src = sourceAccount, let dst = destinationAccount else { return }
        guard let amt = Decimal(string: amountStr.trimmingCharacters(in: .whitespaces)), amt > 0 else {
            errorMessage = "Enter a valid positive amount."
            return
        }
        do {
            _ = try BankingService.transferBetweenAccounts(
                from: src,
                to: dst,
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
