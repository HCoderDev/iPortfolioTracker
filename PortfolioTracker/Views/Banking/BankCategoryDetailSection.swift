//
//  BankCategoryDetailSection.swift
//  PortfolioTracker
//
//  Dedicated Bank Accounts + nested FDs & RDs management inside a Bank Category.
//

import SwiftUI
import SwiftData

struct BankCategoryDetailSection: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \BankAccount.nickname) private var allBankAccounts: [BankAccount]
    
    let category: Category
    let bankAccounts: [BankAccount]
    let searchText: String
    
    private var unlinkedAccounts: [BankAccount] {
        allBankAccounts.filter { $0.category == nil && $0.status != .archived }
    }
    
    @State private var showAddBankSheet = false
    @State private var accountToEdit: BankAccount?
    @State private var txContext: BankTransactionSheetContext?
    @State private var depositCreationContext: DepositCreationContext?
    @State private var cardCreationAccount: BankAccount?
    @State private var cardToPay: CreditCard?
    @State private var showTransferSheet = false
    @State private var transferSource: BankAccount?
    
    struct DepositCreationContext: Identifiable {
        let id = UUID()
        let account: BankAccount
        let kind: DepositKind
    }
    
    private var activeCategoryAccounts: [BankAccount] {
        let base = bankAccounts.filter { $0.status != .archived }
        if searchText.isEmpty { return base }
        let q = searchText.lowercased()
        return base.filter { acc in
            acc.bankName.lowercased().contains(q) ||
            acc.nickname.lowercased().contains(q) ||
            acc.fixedDeposits.contains { $0.displayName.lowercased().contains(q) }
        }
    }
    
    private var totalBankBalances: Decimal {
        bankAccounts
            .filter { $0.status != .archived }
            .reduce(Decimal.zero) { $0 + $1.currentBalance }
    }
    
    private var totalDepositValues: Decimal {
        bankAccounts
            .filter { $0.status != .archived }
            .reduce(Decimal.zero) { $0 + $1.totalActiveFDValue }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Bank Category Action Header Card
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("BANKS, FDs & RDs")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.2)
                            .foregroundStyle(AppTheme.profit)
                        Text("\(activeCategoryAccounts.count) Bank Account\(activeCategoryAccounts.count == 1 ? "" : "s")")
                            .font(.headline)
                    }
                    Spacer()
                    if activeCategoryAccounts.count >= 2 {
                        Button {
                            transferSource = activeCategoryAccounts.first
                            showTransferSheet = true
                        } label: {
                            Label("Transfer", systemImage: "arrow.left.arrow.right")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Button {
                        showAddBankSheet = true
                    } label: {
                        Label("Add Bank", systemImage: "plus.circle.fill")
                            .font(.caption.weight(.bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.profit)
                    .controlSize(.small)
                }
                
                Divider()
                
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Available Balances")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(totalBankBalances.formattedINR())
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.accent)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Active FDs & RDs")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(totalDepositValues.formattedINR())
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.accentSecondary)
                    }
                }
            }
            .modifier(AppTheme.cardStyle())
            .padding(.horizontal)
            
            if !unlinkedAccounts.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "link.badge.plus")
                        .font(.title3)
                        .foregroundStyle(AppTheme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(unlinkedAccounts.count) Standalone Bank Account\(unlinkedAccounts.count == 1 ? "" : "s") Found")
                            .font(.caption.weight(.bold))
                        Text("Link them to '\(category.name)' so they appear in this category's dashboard summary.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Link All") {
                        for acc in unlinkedAccounts {
                            acc.category = category
                            if !category.bankAccounts.contains(where: { $0.id == acc.id }) {
                                category.bankAccounts.append(acc)
                            }
                        }
                        try? modelContext.save()
                    }
                    .font(.caption.weight(.bold))
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.accent)
                    .controlSize(.small)
                }
                .modifier(AppTheme.cardStyle())
                .padding(.horizontal)
            }
            
            if activeCategoryAccounts.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "building.columns.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(AppTheme.profit)
                    Text("No Banks Added Yet")
                        .font(.headline)
                    Text("Add a bank account with its opening balance, then add Fixed Deposits (FD) or Recurring Deposits (RD) directly under that bank.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        showAddBankSheet = true
                    } label: {
                        Label("Add First Bank", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.profit)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .modifier(AppTheme.cardStyle())
                .padding(.horizontal)
            } else {
                ForEach(activeCategoryAccounts) { account in
                    bankWithDepositsCard(account: account)
                        .padding(.horizontal)
                }
            }
        }
        .sheet(isPresented: $showAddBankSheet) {
            BankAccountFormSheet(accountToEdit: nil, defaultCategory: category)
        }
        .sheet(item: $accountToEdit) { acc in
            BankAccountFormSheet(accountToEdit: acc, defaultCategory: category)
        }
        .sheet(item: $txContext) { ctx in
            BankTransactionSheet(account: ctx.account, initialType: ctx.initialType)
        }
        .sheet(item: $depositCreationContext) { ctx in
            CreateFixedDepositSheet(preselectedAccount: ctx.account, initialDepositKind: ctx.kind)
        }
        .sheet(item: $cardCreationAccount) { acc in
            CreateCreditCardSheet(preselectedAccount: acc)
        }
        .sheet(item: $cardToPay) { card in
            PayCreditCardBillSheet(card: card, preselectedBankAccount: card.bankAccount)
        }
        .sheet(isPresented: $showTransferSheet) {
            BankTransferSheet(preselectedSource: transferSource)
        }
        .onAppear {
            _ = try? BankingService.ensureDefaultCashInHandAccount(for: category, in: modelContext)
            try? BankingService.seedDefaultExpenseCategoriesIfNeeded(in: modelContext)
        }
    }
    
    @ViewBuilder
    private func bankWithDepositsCard(account: BankAccount) -> some View {
        let openDeposits = account.fixedDeposits
            .filter { $0.status.isOpen }
            .sorted { $0.maturityDate < $1.maturityDate }
        let closedDeposits = account.fixedDeposits
            .filter { !$0.status.isOpen }
            .sorted { ($0.closedAt ?? $0.maturityDate) > ($1.closedAt ?? $1.maturityDate) }
        
        VStack(alignment: .leading, spacing: 12) {
            // Bank Account Header
            NavigationLink(destination: BankAccountDetailView(account: account)) {
                HStack(alignment: .top) {
                    Image(systemName: account.accountType.icon)
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(AppTheme.heroGradient)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(account.bankName) · \(account.accountType.rawValue)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.accent)
                        Text(account.nickname)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("\(account.maskedAccountNumber) · \(account.interestRate.doubleValue.formatted2)% p.a.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    
                    Spacer()
                    
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(account.currentBalance.formattedINR())
                            .font(.title3.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                        Text("Balance")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
            
            // Quick Bank & Deposit Actions
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if account.isCashInHand || account.accountType == .cash {
                        pillButton("Spend Cash", icon: "bag.fill", color: AppTheme.warning) {
                            txContext = BankTransactionSheetContext(account: account, initialType: .cashSpend)
                        }
                        pillButton("Add Cash", icon: "plus.circle.fill", color: AppTheme.profit) {
                            txContext = BankTransactionSheetContext(account: account, initialType: .deposit)
                        }
                        pillButton("Withdraw from Bank", icon: "arrow.down.left.circle.fill", color: .teal) {
                            transferSource = activeCategoryAccounts.first(where: { !$0.isCashInHand })
                            showTransferSheet = true
                        }
                    } else {
                        pillButton("Add Money", icon: "plus.circle.fill", color: AppTheme.profit) {
                            txContext = BankTransactionSheetContext(account: account, initialType: .deposit)
                        }
                        pillButton("Withdraw / Spend", icon: "minus.circle.fill", color: AppTheme.loss) {
                            txContext = BankTransactionSheetContext(account: account, initialType: .withdrawal)
                        }
                        pillButton("Interest", icon: "percent", color: AppTheme.accent) {
                            txContext = BankTransactionSheetContext(account: account, initialType: .interestCredit)
                        }
                        pillButton("+ FD", icon: "lock.shield.fill", color: AppTheme.accentSecondary) {
                            depositCreationContext = DepositCreationContext(account: account, kind: .fixedDeposit)
                        }
                        pillButton("+ RD", icon: "repeat.circle.fill", color: .teal) {
                            depositCreationContext = DepositCreationContext(account: account, kind: .recurringDeposit)
                        }
                        pillButton("+ Card", icon: "creditcard.fill", color: .indigo) {
                            cardCreationAccount = account
                        }
                        pillButton("Edit", icon: "pencil", color: .secondary) {
                            accountToEdit = account
                        }
                    }
                }
            }
            
            // Nested Fixed Deposits, Recurring Deposits & Credit Cards under this Bank
            if !account.isCashInHand && account.accountType != .cash {
            Divider()
            
            HStack {
                Text("FDs & RDs under \(account.nickname) (\(openDeposits.count) active)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !openDeposits.isEmpty {
                    Text(account.totalActiveFDValue.formattedINR())
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.accentSecondary)
                }
            }
            
            if openDeposits.isEmpty && closedDeposits.isEmpty {
                Text("No FDs or RDs under this bank yet. Tap + FD or + RD above.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(openDeposits) { dep in
                    NavigationLink(destination: FixedDepositDetailView(fixedDeposit: dep)) {
                        depositMiniRow(dep)
                    }
                    .buttonStyle(.plain)
                }
                if !closedDeposits.isEmpty {
                    Text("\(closedDeposits.count) Closed / Renewed Deposit\(closedDeposits.count == 1 ? "" : "s")")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            
            if !account.creditCards.isEmpty {
                Divider()
                HStack {
                    Text("Credit Cards (\(account.creditCards.count))")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Dues: \(account.totalCreditCardOutstanding.formattedINR())")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(account.totalCreditCardOutstanding > 0 ? AppTheme.loss : AppTheme.profit)
                }
                ForEach(account.creditCards.sorted(by: { $0.cardName < $1.cardName })) { card in
                    HStack(spacing: 10) {
                        NavigationLink(destination: CreditCardDetailView(creditCard: card)) {
                            HStack(spacing: 8) {
                                Image(systemName: "creditcard.fill")
                                    .font(.caption)
                                    .foregroundStyle(.indigo)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(card.displayTitle)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("Limit \(card.creditLimit.formattedINR()) · Avail \(card.availableCredit.formattedINR())")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(card.currentOutstanding.formattedINR())
                                .font(.caption.weight(.bold))
                                .foregroundStyle(card.currentOutstanding > 0 ? AppTheme.loss : AppTheme.profit)
                            if card.currentOutstanding > 0 {
                                Button("Pay") {
                                    cardToPay = card
                                }
                                .font(.system(size: 10, weight: .bold))
                                .buttonStyle(.borderedProminent)
                                .tint(AppTheme.profit)
                                .controlSize(.mini)
                            }
                        }
                    }
                    .padding(8)
                    .background(Color(.tertiarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            }
        }
        .modifier(AppTheme.cardStyle())
    }
    
    private func depositMiniRow(_ dep: FixedDeposit) -> some View {
        let urgency = dep.urgencyStatus()
        return HStack(spacing: 10) {
            Text(dep.depositKind.shortLabel)
                .font(.system(size: 10, weight: .bold))
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background((dep.isRecurringDeposit ? Color.teal : AppTheme.accentSecondary).opacity(0.15))
                .foregroundStyle(dep.isRecurringDeposit ? .teal : AppTheme.accentSecondary)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            
            VStack(alignment: .leading, spacing: 2) {
                Text(dep.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                if dep.isRecurringDeposit {
                    Text("RD \((dep.monthlyInstallment ?? 0).formattedINR())/mo · \(dep.installmentsPaidCount ?? 1)/\(dep.totalInstallmentsCount ?? 12) paid · \(dep.interestRate.doubleValue.formatted2)%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Principal \(dep.principalAmount.formattedINR()) · \(dep.interestRate.doubleValue.formatted2)% · Matures \(dep.maturityDate.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 2) {
                Text(dep.currentValuation().formattedINR())
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.accent)
                Text(dep.remainingDays() == 0 ? "Matured" : "\(dep.remainingDays())d left")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(urgency.color)
            }
        }
        .padding(8)
        .background(Color(.tertiarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
    
    private func pillButton(_ title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(color)
                Text(title)
                    .font(.caption2.weight(.semibold))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(color.opacity(0.1))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
