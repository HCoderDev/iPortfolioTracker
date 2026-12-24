//
//  ExpensesDashboardView.swift
//  PortfolioTracker
//
//  Monthly, Yearly, and Decadely (10-Year) Expense Tracking & Statistics
//  starting from December 2026, with separate Expense Categories CRUD.
//

import SwiftUI
import SwiftData
import Charts

struct ExpensesDashboardView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ExpenseEntry.expenseDate, order: .reverse) private var allExpenses: [ExpenseEntry]
    @Query(sort: \ExpenseCategory.name) private var expenseCategories: [ExpenseCategory]
    
    @State private var periodType: ExpensePeriodType = .monthly
    @State private var selectedYear: Int = max(BankingPortfolioIntegration.expenseTrackingStartYear, Calendar.current.component(.year, from: Date()))
    @State private var selectedMonth: Int = {
        let cal = Calendar.current
        let now = Date()
        let y = cal.component(.year, from: now)
        let m = cal.component(.month, from: now)
        return (y == 2026 && m < 12) ? 12 : m
    }()
    @State private var decadeStartYear: Int = BankingPortfolioIntegration.expenseTrackingStartYear
    @State private var selectedCategoryFilter: String = "All Categories"
    @State private var selectedSourceFilter: String = "All Sources"
    @State private var searchText = ""
    
    @State private var showRecordExpense = false
    @State private var showManageCategories = false
    
    private var availableYears: [Int] {
        let cal = Calendar.current
        let yearsInData = allExpenses.map { cal.component(.year, from: $0.expenseDate) }
        let currentYr = max(BankingPortfolioIntegration.expenseTrackingStartYear, cal.component(.year, from: Date()))
        var set = Set(yearsInData)
        set.insert(BankingPortfolioIntegration.expenseTrackingStartYear)
        set.insert(currentYr)
        return set.filter { $0 >= BankingPortfolioIntegration.expenseTrackingStartYear }.sorted(by: >)
    }
    
    private var availableMonthsForSelectedYear: [Int] {
        if selectedYear == BankingPortfolioIntegration.expenseTrackingStartYear {
            return [12] // Starting Dec 2026
        }
        return Array(1...12)
    }
    
    private var periodExpenses: [ExpenseEntry] {
        let base: [ExpenseEntry]
        switch periodType {
        case .monthly:
            base = BankingPortfolioIntegration.monthlyExpenses(entries: allExpenses, year: selectedYear, month: selectedMonth)
        case .yearly:
            base = BankingPortfolioIntegration.yearlyExpenses(entries: allExpenses, year: selectedYear)
        case .decadely:
            base = BankingPortfolioIntegration.decadelyExpenses(entries: allExpenses, startYear: decadeStartYear)
        }
        
        return base.filter { exp in
            let catName = exp.expenseCategory?.name ?? "Uncategorized"
            if selectedCategoryFilter != "All Categories" && catName != selectedCategoryFilter { return false }
            if selectedSourceFilter != "All Sources" && exp.paymentSource.rawValue != selectedSourceFilter { return false }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                let matchTitle = exp.title.lowercased().contains(q)
                let matchMerchant = exp.merchant?.lowercased().contains(q) ?? false
                let matchCat = catName.lowercased().contains(q)
                let matchNotes = exp.notes?.lowercased().contains(q) ?? false
                if !matchTitle && !matchMerchant && !matchCat && !matchNotes { return false }
            }
            return true
        }
    }
    
    private var totalPeriodSpend: Decimal {
        BankingPortfolioIntegration.totalExpenseAmount(periodExpenses)
    }
    
    private var categoryBreakdown: [(categoryName: String, colorHex: String, iconName: String, amount: Decimal, count: Int)] {
        BankingPortfolioIntegration.expenseBreakdownByCategory(periodExpenses)
    }
    
    private var sourceBreakdown: [(source: ExpensePaymentSource, amount: Decimal, count: Int)] {
        BankingPortfolioIntegration.expenseBreakdownBySource(periodExpenses)
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Header & Period Controls
                VStack(spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("EXPENSES & SPEND ANALYTICS")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(1.1)
                                .foregroundStyle(AppTheme.warning)
                            Text("Tracking from Dec 2026")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            showManageCategories = true
                        } label: {
                            Label("Categories", systemImage: "folder.badge.gearshape")
                                .font(.caption.weight(.bold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        
                        Button {
                            showRecordExpense = true
                        } label: {
                            Label("Add", systemImage: "plus.circle.fill")
                                .font(.caption.weight(.bold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppTheme.warning)
                        .controlSize(.small)
                    }
                    
                    Picker("Period", selection: $periodType) {
                        ForEach(ExpensePeriodType.allCases) { p in
                            Text(p.rawValue).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)
                    
                    HStack {
                        if periodType == .monthly || periodType == .yearly {
                            Picker("Year", selection: $selectedYear) {
                                ForEach(availableYears, id: \.self) { yr in
                                    Text(String(yr)).tag(yr)
                                }
                            }
                            .pickerStyle(.menu)
                        }
                        if periodType == .monthly {
                            let formatter = DateFormatter()
                            Picker("Month", selection: $selectedMonth) {
                                ForEach(availableMonthsForSelectedYear, id: \.self) { m in
                                    Text(formatter.monthSymbols[m - 1]).tag(m)
                                }
                            }
                            .pickerStyle(.menu)
                        }
                        if periodType == .decadely {
                            Picker("Decade", selection: $decadeStartYear) {
                                Text("2026–2035").tag(2026)
                                Text("2036–2045").tag(2036)
                            }
                            .pickerStyle(.menu)
                        }
                        Spacer()
                        Picker("Source", selection: $selectedSourceFilter) {
                            Text("All Sources").tag("All Sources")
                            ForEach(ExpensePaymentSource.allCases) { src in
                                Text(src.rawValue).tag(src.rawValue)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Search title, merchant, category...", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.subheadline)
                    }
                    .padding(8)
                    .background(Color(.tertiarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .modifier(AppTheme.cardStyle())
                
                // Hero Spend Card + Statistics
                spendStatisticsCards
                
                // Charts
                trendChartCard
                
                // Category Breakdown with Budgets
                if !categoryBreakdown.isEmpty {
                    categoryBreakdownCard
                }
                
                // Payment Source Breakdown
                if !sourceBreakdown.isEmpty {
                    sourceBreakdownCard
                }
                
                // Expense Transactions List
                expensesListCard
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Expenses")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            try? BankingService.seedDefaultExpenseCategoriesIfNeeded(in: modelContext)
        }
        .onChange(of: selectedYear) { _, yr in
            if yr == BankingPortfolioIntegration.expenseTrackingStartYear && selectedMonth < 12 {
                selectedMonth = 12
            }
        }
        .sheet(isPresented: $showRecordExpense) {
            RecordExpenseSheet()
        }
        .sheet(isPresented: $showManageCategories) {
            ExpenseCategoriesSheet()
        }
    }
    
    private var spendStatisticsCards: some View {
        let count = periodExpenses.count
        let topCat = categoryBreakdown.first
        let monthlySpendVal = BankingPortfolioIntegration.totalExpenseAmount(
            BankingPortfolioIntegration.monthlyExpenses(entries: allExpenses, year: selectedYear, month: selectedMonth)
        )
        let yearlySpendVal = BankingPortfolioIntegration.totalExpenseAmount(
            BankingPortfolioIntegration.yearlyExpenses(entries: allExpenses, year: selectedYear)
        )
        
        return VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(periodHeaderTitle)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(count) expense\(count == 1 ? "" : "s")")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text(totalPeriodSpend.formattedINR())
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.loss)
                
                if let top = topCat {
                    Text("Top Category: \(top.categoryName) (\(top.amount.formattedINR()))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(AppTheme.cardStyle())
            
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("MONTHLY SPEND")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                    Text(monthlySpendVal.formattedINR())
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.warning)
                    Text(monthYearLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(AppTheme.cardStyle())
                
                VStack(alignment: .leading, spacing: 3) {
                    Text("YEARLY SPEND (\(String(selectedYear)))")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                    Text(yearlySpendVal.formattedINR())
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.accent)
                    let monthsElapsed = (selectedYear == 2026) ? 1 : 12
                    Text("Avg: \((yearlySpendVal / Decimal(monthsElapsed)).formattedINR())/mo")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(AppTheme.cardStyle())
            }
        }
    }
    
    private var monthYearLabel: String {
        let f = DateFormatter()
        return "\(f.shortMonthSymbols[selectedMonth - 1]) \(selectedYear)"
    }
    
    private var periodHeaderTitle: String {
        switch periodType {
        case .monthly: return "TOTAL SPEND (\(monthYearLabel.uppercased()))"
        case .yearly: return "TOTAL SPEND (YEAR \(selectedYear))"
        case .decadely: return "TOTAL SPEND (DECADE \(decadeStartYear)–\(decadeStartYear + 9))"
        }
    }
    
    @ViewBuilder
    private var trendChartCard: some View {
        if periodType == .yearly {
            let series = BankingPortfolioIntegration.yearlyMonthlySpendSeries(entries: allExpenses, year: selectedYear)
            if series.contains(where: { $0.amount > 0 }) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Monthly Spend Trend (\(String(selectedYear)))")
                        .font(.headline)
                    Divider()
                    Chart(series, id: \.month) { item in
                        BarMark(x: .value("Month", item.label), y: .value("Spend", item.amount))
                            .foregroundStyle(AppTheme.warning)
                            .cornerRadius(5)
                    }
                    .chartYAxis {
                        AxisMarks { val in
                            AxisGridLine()
                            if let d = val.as(Double.self) {
                                AxisValueLabel { Text(d.formattedCompactChart(currencyCode: "INR")).font(.caption2) }
                            }
                        }
                    }
                    .frame(height: 180)
                }
                .modifier(AppTheme.cardStyle())
            }
        } else if periodType == .decadely {
            let series = BankingPortfolioIntegration.decadelyYearlySpendSeries(entries: allExpenses, startYear: decadeStartYear)
            VStack(alignment: .leading, spacing: 10) {
                Text("Decadely Spend Trend (\(decadeStartYear)–\(decadeStartYear + 9))")
                    .font(.headline)
                Divider()
                Chart(series, id: \.year) { item in
                    BarMark(x: .value("Year", item.label), y: .value("Spend", item.amount))
                        .foregroundStyle(AppTheme.loss)
                        .cornerRadius(5)
                }
                .chartYAxis {
                    AxisMarks { val in
                        AxisGridLine()
                        if let d = val.as(Double.self) {
                            AxisValueLabel { Text(d.formattedCompactChart(currencyCode: "INR")).font(.caption2) }
                        }
                    }
                }
                .frame(height: 180)
            }
            .modifier(AppTheme.cardStyle())
        }
    }
    
    private var categoryBreakdownCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Spend by Expense Category")
                .font(.headline)
            Divider()
            ForEach(categoryBreakdown, id: \.categoryName) { item in
                let pct = totalPeriodSpend > 0 ? (item.amount.doubleValue / totalPeriodSpend.doubleValue) * 100.0 : 0.0
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: item.iconName)
                            .font(.caption)
                            .foregroundStyle(Color(hex: item.colorHex))
                        Text(item.categoryName)
                            .font(.subheadline.weight(.semibold))
                        Text("(\(item.count))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(pct.formatted1)%")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(item.amount.formattedINR())
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                    }
                    if periodType == .monthly,
                       let budget = expenseCategories.first(where: { $0.name == item.categoryName })?.monthlyBudget,
                       budget > 0 {
                        let ratio = min(1.0, item.amount.doubleValue / budget.doubleValue)
                        ProgressView(value: ratio)
                            .tint(item.amount > budget ? AppTheme.loss : AppTheme.profit)
                        Text("Budget: \(budget.formattedINR())")
                            .font(.caption2)
                            .foregroundStyle(item.amount > budget ? AppTheme.loss : .secondary)
                    }
                }
                .padding(.vertical, 2)
                Divider()
            }
        }
        .modifier(AppTheme.cardStyle())
    }
    
    private var sourceBreakdownCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Spend by Payment Source")
                .font(.headline)
            Divider()
            ForEach(sourceBreakdown, id: \.source.id) { item in
                HStack {
                    Label(item.source.rawValue, systemImage: item.source.icon)
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text("\(item.count) tx · \(item.amount.formattedINR())")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                }
                Divider()
            }
        }
        .modifier(AppTheme.cardStyle())
    }
    
    private var expensesListCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Expense Transactions (\(periodExpenses.count))")
                    .font(.headline)
                Spacer()
                Picker("Category", selection: $selectedCategoryFilter) {
                    Text("All Categories").tag("All Categories")
                    ForEach(expenseCategories) { cat in
                        Text(cat.name).tag(cat.name)
                    }
                    Text("Uncategorized").tag("Uncategorized")
                }
                .pickerStyle(.menu)
            }
            Divider()
            if periodExpenses.isEmpty {
                ContentUnavailableView(
                    "No Expenses Recorded",
                    systemImage: "bag",
                    description: Text("Link any bank debit, Cash in Hand spend, or Credit Card transaction as an expense, or tap Add above.")
                )
                .padding(.vertical, 16)
            } else {
                ForEach(periodExpenses) { exp in
                    HStack(spacing: 10) {
                        Image(systemName: exp.expenseCategory?.iconName ?? "tag.fill")
                            .font(.subheadline)
                            .foregroundStyle(exp.expenseCategory?.color ?? .secondary)
                            .frame(width: 28, height: 28)
                            .background((exp.expenseCategory?.color ?? .secondary).opacity(0.14))
                            .clipShape(Circle())
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text(exp.title)
                                .font(.subheadline.weight(.semibold))
                            HStack(spacing: 6) {
                                Text(exp.expenseDate.formatted(date: .abbreviated, time: .omitted))
                                Text("·")
                                Text(exp.expenseCategory?.name ?? "Uncategorized")
                                Text("·")
                                Text(exp.paymentSource.rawValue)
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("-\(exp.amount.formattedINR())")
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.loss)
                    }
                    .padding(.vertical, 3)
                    Divider()
                }
            }
        }
        .modifier(AppTheme.cardStyle())
    }
}

// MARK: - Record Standalone Expense Sheet

struct RecordExpenseSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<ExpenseCategory> { !$0.isArchived }, sort: \ExpenseCategory.name) private var expenseCategories: [ExpenseCategory]
    @Query(filter: #Predicate<BankAccount> { $0.statusRaw != "Archived" }, sort: \BankAccount.nickname) private var bankAccounts: [BankAccount]
    @Query(filter: #Predicate<CreditCard> { $0.statusRaw == "Active" }, sort: \CreditCard.cardName) private var creditCards: [CreditCard]
    
    @State private var paymentSource: ExpensePaymentSource = .cashInHand
    @State private var selectedBankAccount: BankAccount?
    @State private var selectedCreditCard: CreditCard?
    @State private var selectedExpenseCategory: ExpenseCategory?
    @State private var title = ""
    @State private var merchant = ""
    @State private var amountStr = ""
    @State private var date = Date()
    @State private var notes = ""
    @State private var errorMessage: String?
    
    private var activeExpenseCategories: [ExpenseCategory] {
        expenseCategories.filter { !$0.isArchived }
    }
    
    private var cashAccounts: [BankAccount] {
        bankAccounts.filter { ($0.isCashInHand || $0.accountType == .cash) && $0.status != .archived }
    }
    
    private var regularBankAccounts: [BankAccount] {
        bankAccounts.filter { !$0.isCashInHand && $0.accountType != .cash && $0.status != .archived }
    }
    
    private var activeCards: [CreditCard] {
        creditCards.filter { $0.status == .active }
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Payment Source") {
                    Picker("Paid Via", selection: $paymentSource) {
                        ForEach(ExpensePaymentSource.allCases) { src in
                            Label(src.rawValue, systemImage: src.icon).tag(src)
                        }
                    }
                    .pickerStyle(.segmented)
                    
                    if paymentSource == .cashInHand {
                        if let cash = cashAccounts.first {
                            LabeledContent("Wallet", value: "\(cash.displayTitle) (\(cash.currentBalance.formattedINR()))")
                        } else {
                            Text("Default 'Cash in Hand' wallet will be created automatically.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if paymentSource == .bankAccount {
                        Picker("Bank Account", selection: $selectedBankAccount) {
                            Text("Select Account...").tag(nil as BankAccount?)
                            ForEach(regularBankAccounts) { acc in
                                Text("\(acc.displayTitle) (\(acc.currentBalance.formattedINR()))").tag(acc as BankAccount?)
                            }
                        }
                    } else {
                        Picker("Credit Card", selection: $selectedCreditCard) {
                            Text("Select Card...").tag(nil as CreditCard?)
                            ForEach(activeCards) { card in
                                Text("\(card.displayTitle) (Avail: \(card.availableCredit.formattedINR()))").tag(card as CreditCard?)
                            }
                        }
                    }
                }
                
                Section("Expense Details") {
                    Picker("Expense Category", selection: $selectedExpenseCategory) {
                        Text("Uncategorized").tag(nil as ExpenseCategory?)
                        ForEach(activeExpenseCategories) { cat in
                            Label(cat.name, systemImage: cat.iconName).tag(cat as ExpenseCategory?)
                        }
                    }
                    TextField("Title / Description (e.g. Grocery Store)", text: $title)
                    TextField("Merchant (Optional)", text: $merchant)
                    TextField("Amount (₹)", text: $amountStr)
                        .keyboardType(.decimalPad)
                    DatePicker("Expense Date", selection: $date, displayedComponents: .date)
                    TextField("Notes (Optional)", text: $notes)
                }
            }
            .navigationTitle("Record Expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .bold()
                        .disabled(!isValid)
                }
            }
            .onAppear {
                try? BankingService.seedDefaultExpenseCategoriesIfNeeded(in: modelContext)
                if selectedExpenseCategory == nil { selectedExpenseCategory = activeExpenseCategories.first }
                if selectedBankAccount == nil { selectedBankAccount = regularBankAccounts.first }
                if selectedCreditCard == nil { selectedCreditCard = activeCards.first }
            }
            .alert("Expense Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
    
    private var isValid: Bool {
        guard let amt = Decimal(string: amountStr.trimmingCharacters(in: .whitespaces)), amt > 0 else { return false }
        switch paymentSource {
        case .cashInHand: return true
        case .bankAccount: return selectedBankAccount != nil
        case .creditCard: return selectedCreditCard != nil
        }
    }
    
    private func save() {
        guard let amt = Decimal(string: amountStr.trimmingCharacters(in: .whitespaces)), amt > 0 else { return }
        let desc = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (selectedExpenseCategory?.name ?? "Expense")
            : title.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            switch paymentSource {
            case .cashInHand:
                let cash = try BankingService.ensureDefaultCashInHandAccount(in: modelContext)
                _ = try BankingService.recordBankTransaction(
                    account: cash,
                    type: .cashSpend,
                    amount: amt,
                    date: date,
                    description: desc,
                    notes: notes.isEmpty ? nil : notes,
                    expenseCategory: selectedExpenseCategory,
                    linkAsExpense: true,
                    expenseMerchant: merchant.isEmpty ? nil : merchant,
                    in: modelContext
                )
            case .bankAccount:
                guard let bank = selectedBankAccount else { return }
                _ = try BankingService.recordBankTransaction(
                    account: bank,
                    type: .withdrawal,
                    amount: amt,
                    date: date,
                    description: desc,
                    notes: notes.isEmpty ? nil : notes,
                    expenseCategory: selectedExpenseCategory,
                    linkAsExpense: true,
                    expenseMerchant: merchant.isEmpty ? nil : merchant,
                    in: modelContext
                )
            case .creditCard:
                guard let card = selectedCreditCard else { return }
                _ = try BankingService.recordCreditCardTransaction(
                    card: card,
                    type: .purchase,
                    amount: amt,
                    date: date,
                    description: desc,
                    merchant: merchant.isEmpty ? nil : merchant,
                    markAsExpense: true,
                    expenseCategory: selectedExpenseCategory,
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

// MARK: - Expense Categories CRUD Sheet

struct ExpenseCategoriesSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ExpenseCategory.name) private var categories: [ExpenseCategory]
    
    @State private var showAddForm = false
    @State private var categoryToEdit: ExpenseCategory?
    
    var body: some View {
        NavigationStack {
            List {
                ForEach(categories) { cat in
                    HStack(spacing: 12) {
                        Image(systemName: cat.iconName)
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(cat.color)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(cat.name)
                                    .font(.subheadline.weight(.semibold))
                                if cat.isArchived {
                                    Text("ARCHIVED")
                                        .font(.system(size: 8, weight: .bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.gray.opacity(0.2))
                                        .clipShape(Capsule())
                                }
                            }
                            if let budget = cat.monthlyBudget, budget > 0 {
                                Text("Monthly Budget: \(budget.formattedINR())")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button {
                            categoryToEdit = cat
                        } label: {
                            Image(systemName: "pencil.circle.fill")
                                .foregroundStyle(AppTheme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .onDelete { offsets in
                    for idx in offsets {
                        try? BankingService.deleteExpenseCategory(categories[idx], in: modelContext)
                    }
                }
            }
            .navigationTitle("Expense Categories")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { showAddForm = true } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                }
            }
            .onAppear {
                try? BankingService.seedDefaultExpenseCategoriesIfNeeded(in: modelContext)
            }
            .sheet(isPresented: $showAddForm) {
                ExpenseCategoryFormSheet(categoryToEdit: nil)
            }
            .sheet(item: $categoryToEdit) { cat in
                ExpenseCategoryFormSheet(categoryToEdit: cat)
            }
        }
    }
}

struct ExpenseCategoryFormSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    let categoryToEdit: ExpenseCategory?
    
    @State private var name = ""
    @State private var iconName = "tag.fill"
    @State private var colorHex = "0A84FF"
    @State private var budgetStr = ""
    @State private var isArchived = false
    @State private var notes = ""
    
    private let iconOptions = ["cart.fill", "fork.knife", "car.fill", "bolt.fill", "bag.fill", "cross.case.fill", "airplane", "film.fill", "house.fill", "book.fill", "gift.fill", "tag.fill"]
    private let colorOptions = ["0A84FF", "30D158", "FF9F0A", "FF453A", "5E5CE6", "BF5AF2", "64D2FF", "FF375F", "AC8E68"]
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Category Details") {
                    TextField("Category Name", text: $name)
                    TextField("Monthly Budget (Optional, ₹)", text: $budgetStr)
                        .keyboardType(.decimalPad)
                    if categoryToEdit != nil {
                        Toggle("Archived", isOn: $isArchived)
                    }
                    TextField("Notes (Optional)", text: $notes)
                }
                
                Section("Icon") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                        ForEach(iconOptions, id: \.self) { icon in
                            Button {
                                iconName = icon
                            } label: {
                                Image(systemName: icon)
                                    .frame(width: 34, height: 34)
                                    .background(iconName == icon ? Color(hex: colorHex) : Color(.tertiarySystemFill))
                                    .foregroundStyle(iconName == icon ? .white : .primary)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                
                Section("Color") {
                    HStack(spacing: 10) {
                        ForEach(colorOptions, id: \.self) { hex in
                            Button {
                                colorHex = hex
                            } label: {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 26, height: 26)
                                    .overlay(Circle().stroke(Color.primary, lineWidth: colorHex == hex ? 2.5 : 0))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                
                if let cat = categoryToEdit {
                    Section {
                        Button("Delete Category", role: .destructive) {
                            try? BankingService.deleteExpenseCategory(cat, in: modelContext)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(categoryToEdit == nil ? "New Expense Category" : "Edit Expense Category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .bold()
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let cat = categoryToEdit {
                    name = cat.name
                    iconName = cat.iconName
                    colorHex = cat.colorHex
                    budgetStr = cat.monthlyBudget.map { "\($0)" } ?? ""
                    isArchived = cat.isArchived
                    notes = cat.notes ?? ""
                }
            }
        }
    }
    
    private func save() {
        let budget = Decimal(string: budgetStr.trimmingCharacters(in: .whitespaces))
        if let cat = categoryToEdit {
            try? BankingService.updateExpenseCategory(
                cat,
                name: name,
                iconName: iconName,
                colorHex: colorHex,
                monthlyBudget: budget,
                isArchived: isArchived,
                notes: notes.isEmpty ? nil : notes,
                in: modelContext
            )
        } else {
            _ = try? BankingService.createExpenseCategory(
                name: name,
                iconName: iconName,
                colorHex: colorHex,
                monthlyBudget: budget,
                notes: notes.isEmpty ? nil : notes,
                in: modelContext
            )
        }
        dismiss()
    }
}
