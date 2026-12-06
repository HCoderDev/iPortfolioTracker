//
//  BankingModuleView.swift
//  PortfolioTracker
//

import SwiftUI
import SwiftData

enum BankingSubSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case accounts = "Bank Accounts"
    case fixedDeposits = "Fixed Deposits"
    case creditCards = "Credit Cards"
    case expenses = "Expenses"
    case calendar = "Maturity Calendar"
    case interestIncome = "Interest Income"
    case transactions = "Transactions"
    
    var id: String { rawValue }
    
    var icon: String {
        switch self {
        case .overview: return "chart.bar.doc.horizontal.fill"
        case .accounts: return "building.columns.fill"
        case .fixedDeposits: return "lock.shield.fill"
        case .creditCards: return "creditcard.fill"
        case .expenses: return "bag.fill"
        case .calendar: return "calendar.badge.clock"
        case .interestIncome: return "indianrupeesign.circle.fill"
        case .transactions: return "list.bullet.rectangle.portrait.fill"
        }
    }
}

struct BankingModuleView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \BankAccount.nickname) private var accounts: [BankAccount]
    @Query(sort: \FixedDeposit.maturityDate) private var fixedDeposits: [FixedDeposit]
    @Query(sort: \CreditCard.cardName) private var creditCards: [CreditCard]
    @Query(sort: \BankTransaction.transactionDate, order: .reverse) private var transactions: [BankTransaction]
    @Query(sort: \PassiveIncomeEntry.creditDate, order: .reverse) private var passiveIncomeEntries: [PassiveIncomeEntry]
    
    @State private var selectedSection: BankingSubSection = .overview
    @State private var showAddAccount = false
    @State private var showCreateFD = false
    @State private var showCreateCard = false
    @State private var showRecordExpense = false
    @State private var showTransferSheet = false
    @State private var showTestsSheet = false
    
    private var alertBadgeCount: Int {
        let awaiting = BankingPortfolioIntegration.fdsAwaitingInstructions(from: fixedDeposits).count
        let pendingPayouts = BankingPortfolioIntegration.pendingScheduledPayouts(from: fixedDeposits).count
        return awaiting + pendingPayouts
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Sub-navigation tab bar
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(BankingSubSection.allCases) { section in
                        let isSelected = selectedSection == section
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selectedSection = section
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: section.icon)
                                    .font(.system(size: 12, weight: .semibold))
                                Text(section.rawValue)
                                    .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                                if section == .calendar && alertBadgeCount > 0 {
                                    Text("\(alertBadgeCount)")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(AppTheme.loss)
                                        .clipShape(Capsule())
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                Capsule()
                                    .fill(isSelected ? AppTheme.accent : Color(.secondarySystemGroupedBackground))
                            )
                            .foregroundStyle(isSelected ? .white : .primary)
                            .overlay(
                                Capsule()
                                    .stroke(isSelected ? Color.clear : AppTheme.subtleBorder, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background(Color(.systemGroupedBackground))
            
            Divider()
            
            Group {
                switch selectedSection {
                case .overview:
                    BankingDashboardView(
                        accounts: accounts,
                        fixedDeposits: fixedDeposits,
                        passiveIncomeEntries: passiveIncomeEntries,
                        onNavigateSection: { selectedSection = $0 },
                        onAddAccount: { showAddAccount = true },
                        onCreateFD: { showCreateFD = true },
                        onTransfer: { showTransferSheet = true }
                    )
                case .accounts:
                    BankAccountsListView(
                        accounts: accounts,
                        fixedDeposits: fixedDeposits,
                        passiveIncomeEntries: passiveIncomeEntries
                    )
                case .fixedDeposits:
                    FixedDepositsListView(
                        accounts: accounts,
                        fixedDeposits: fixedDeposits
                    )
                case .creditCards:
                    CreditCardsListView(
                        accounts: accounts,
                        creditCards: creditCards
                    )
                case .expenses:
                    ExpensesDashboardView()
                case .calendar:
                    FDMaturityCalendarView(
                        accounts: accounts,
                        fixedDeposits: fixedDeposits
                    )
                case .interestIncome:
                    BankInterestIncomeView(
                        accounts: accounts,
                        fixedDeposits: fixedDeposits,
                        passiveIncomeEntries: passiveIncomeEntries
                    )
                case .transactions:
                    BankTransactionLedgerView(
                        accounts: accounts,
                        transactions: transactions
                    )
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Banking & FDs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        showAddAccount = true
                    } label: {
                        Label("Add Bank Account", systemImage: "plus.rectangle.on.folder")
                    }
                    
                    Button {
                        showCreateFD = true
                    } label: {
                        Label("Create Fixed / Recurring Deposit", systemImage: "lock.shield")
                    }
                    .disabled(BankingPortfolioIntegration.activeBankAccounts(from: accounts).filter { !$0.isCashInHand }.isEmpty)
                    
                    Button {
                        showCreateCard = true
                    } label: {
                        Label("Add Credit Card", systemImage: "creditcard")
                    }
                    .disabled(BankingPortfolioIntegration.activeBankAccounts(from: accounts).filter { !$0.isCashInHand }.isEmpty)
                    
                    Button {
                        showRecordExpense = true
                    } label: {
                        Label("Record Expense", systemImage: "bag.fill")
                    }
                    
                    Button {
                        showTransferSheet = true
                    } label: {
                        Label("Transfer Between Accounts", systemImage: "arrow.left.arrow.right")
                    }
                    .disabled(BankingPortfolioIntegration.activeBankAccounts(from: accounts).count < 2)
                    
                    Divider()
                    
                    Button {
                        showTestsSheet = true
                    } label: {
                        Label("Banking Diagnostics & Tests", systemImage: "checkmark.shield")
                    }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                }
            }
        }
        .sheet(isPresented: $showAddAccount) {
            BankAccountFormSheet(accountToEdit: nil)
        }
        .sheet(isPresented: $showCreateFD) {
            CreateFixedDepositSheet(preselectedAccount: BankingPortfolioIntegration.activeBankAccounts(from: accounts).first(where: { !$0.isCashInHand }))
        }
        .sheet(isPresented: $showCreateCard) {
            CreateCreditCardSheet(preselectedAccount: BankingPortfolioIntegration.activeBankAccounts(from: accounts).first(where: { !$0.isCashInHand }))
        }
        .sheet(isPresented: $showRecordExpense) {
            RecordExpenseSheet()
        }
        .sheet(isPresented: $showTransferSheet) {
            BankTransferSheet(preselectedSource: BankingPortfolioIntegration.activeBankAccounts(from: accounts).first)
        }
        .sheet(isPresented: $showTestsSheet) {
            NavigationStack {
                BankingDiagnosticsView()
            }
        }
    }
}
