//
//  BankAccount.swift
//  PortfolioTracker
//

import Foundation
import SwiftData

@Model
final class BankAccount {
    #Index<BankAccount>([\.id], [\.nickname], [\.statusRaw], [\.isCashInHand])
    var id: UUID = UUID()
    var institution: BankInstitution?
    var category: Category? = nil
    var bankNameSnapshot: String = ""
    var nickname: String = ""
    var accountNumber: String? = nil
    var accountTypeRaw: String = BankAccountType.savings.rawValue
    var ifsc: String? = nil
    var branch: String? = nil
    var accountHolder: String? = nil
    var openingBalance: Decimal = Decimal.zero
    var openingBalanceDate: Date = Date()
    var interestRate: Decimal = Decimal.zero
    var interestCalculationFrequencyRaw: String = InterestFrequency.quarterly.rawValue
    var interestCreditFrequencyRaw: String = InterestFrequency.quarterly.rawValue
    var statusRaw: String = BankAccountStatus.active.rawValue
    var isCashInHand: Bool = false
    var notes: String? = nil
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    
    @Relationship(deleteRule: .cascade, inverse: \BankTransaction.account)
    var transactions: [BankTransaction] = []
    
    @Relationship(deleteRule: .cascade, inverse: \FixedDeposit.bankAccount)
    var fixedDeposits: [FixedDeposit] = []
    
    @Relationship(deleteRule: .cascade, inverse: \CreditCard.bankAccount)
    var creditCards: [CreditCard] = []
    
    @Relationship(deleteRule: .cascade, inverse: \PassiveIncomeEntry.bankAccount)
    var passiveIncomeEntries: [PassiveIncomeEntry] = []
    
    var bankName: String {
        institution?.name.isEmpty == false ? (institution?.name ?? bankNameSnapshot) : bankNameSnapshot
    }
    
    var accountType: BankAccountType {
        get { BankAccountType(rawValue: accountTypeRaw) ?? .savings }
        set { accountTypeRaw = newValue.rawValue }
    }
    
    var interestCalculationFrequency: InterestFrequency {
        get { InterestFrequency(rawValue: interestCalculationFrequencyRaw) ?? .quarterly }
        set { interestCalculationFrequencyRaw = newValue.rawValue }
    }
    
    var interestCreditFrequency: InterestFrequency {
        get { InterestFrequency(rawValue: interestCreditFrequencyRaw) ?? .quarterly }
        set { interestCreditFrequencyRaw = newValue.rawValue }
    }
    
    var status: BankAccountStatus {
        get { BankAccountStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }
    
    var maskedAccountNumber: String {
        guard let raw = accountNumber?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return "Not Set"
        }
        if raw.count <= 4 {
            return raw
        }
        let suffix = String(raw.suffix(4))
        return "•••• \(suffix)"
    }
    
    var displayTitle: String {
        "\(bankName) – \(nickname)"
    }
    
    /// Calculated balance strictly from opening balance (if not already recorded as Opening Balance tx) and ledger transactions.
    var currentBalance: Decimal {
        BankingCalculator.accountBalance(for: self)
    }
    
    var activeFixedDeposits: [FixedDeposit] {
        fixedDeposits.filter { $0.status.isOpen }
    }
    
    var totalActiveFDValue: Decimal {
        activeFixedDeposits.reduce(Decimal.zero) { $0 + $1.currentValuation() }
    }
    
    var activeCreditCards: [CreditCard] {
        creditCards.filter { $0.status == .active }
    }
    
    var totalCreditCardOutstanding: Decimal {
        creditCards.filter { $0.status != .closed }.reduce(Decimal.zero) { $0 + $1.currentOutstanding }
    }
    
    init(
        id: UUID = UUID(),
        institution: BankInstitution? = nil,
        category: Category? = nil,
        bankName: String,
        nickname: String,
        accountNumber: String? = nil,
        accountType: BankAccountType = .savings,
        isCashInHand: Bool = false,
        ifsc: String? = nil,
        branch: String? = nil,
        accountHolder: String? = nil,
        openingBalance: Decimal = Decimal.zero,
        openingBalanceDate: Date = Date(),
        interestRate: Decimal = Decimal.zero,
        interestCalculationFrequency: InterestFrequency = .quarterly,
        interestCreditFrequency: InterestFrequency = .quarterly,
        status: BankAccountStatus = .active,
        notes: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.institution = institution
        self.category = category
        self.bankNameSnapshot = bankName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.nickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        self.accountNumber = accountNumber?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.accountTypeRaw = (isCashInHand ? BankAccountType.cash : accountType).rawValue
        self.isCashInHand = isCashInHand || accountType == .cash
        self.ifsc = ifsc?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.branch = branch?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.accountHolder = accountHolder?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.openingBalance = openingBalance
        self.openingBalanceDate = openingBalanceDate
        self.interestRate = interestRate
        self.interestCalculationFrequencyRaw = interestCalculationFrequency.rawValue
        self.interestCreditFrequencyRaw = interestCreditFrequency.rawValue
        self.statusRaw = status.rawValue
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
