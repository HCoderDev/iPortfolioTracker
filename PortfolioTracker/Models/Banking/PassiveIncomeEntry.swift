//
//  PassiveIncomeEntry.swift
//  PortfolioTracker
//

import Foundation
import SwiftData

@Model
final class PassiveIncomeEntry {
    #Index<PassiveIncomeEntry>([\.id], [\.creditDate], [\.linkedBankTransactionId], [\.idempotencyKey])
    var id: UUID = UUID()
    var incomeSourceRaw: String = "Bank Interest Income"
    var incomeTypeRaw: String = BankIncomeType.savingsInterest.rawValue
    var bankName: String = ""
    var bankAccount: BankAccount?
    var linkedFDId: UUID? = nil
    var linkedFDNameSnapshot: String? = nil
    var linkedBankTransactionId: UUID? = nil
    var linkedFDInterestId: UUID? = nil
    var grossAmount: Decimal = Decimal.zero
    var tdsAmount: Decimal = Decimal.zero
    var netAmount: Decimal = Decimal.zero
    var creditDate: Date = Date()
    var financialYear: String = ""
    var idempotencyKey: String? = nil
    var notes: String? = nil
    var createdAt: Date = Date()
    
    var incomeType: BankIncomeType {
        get { BankIncomeType(rawValue: incomeTypeRaw) ?? .savingsInterest }
        set { incomeTypeRaw = newValue.rawValue }
    }

    /// Only genuine bank/FD interest entries on non-cash bank accounts count as Bank Passive Income.
    /// Dividends, rental/salary credits, and other non-bank entries are tracked separately.
    var isValidBankPassiveIncome: Bool {
        if let acc = bankAccount {
            if acc.isCashInHand || acc.accountType == .cash {
                return false
            }
            if let txId = linkedBankTransactionId,
               let linkedTx = acc.transactions.first(where: { $0.id == txId }) {
                let t = linkedTx.transactionType
                guard t.isInterestIncome || t == .fdClosure || t == .fdRenewal else {
                    return false
                }
            }
        }
        return incomeType.isBankInterest
    }
    
    init(
        id: UUID = UUID(),
        incomeSource: String = "Bank Interest Income",
        incomeType: BankIncomeType,
        bankName: String,
        bankAccount: BankAccount? = nil,
        linkedFDId: UUID? = nil,
        linkedFDNameSnapshot: String? = nil,
        linkedBankTransactionId: UUID? = nil,
        linkedFDInterestId: UUID? = nil,
        grossAmount: Decimal,
        tdsAmount: Decimal = Decimal.zero,
        creditDate: Date = Date(),
        idempotencyKey: String? = nil,
        notes: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.incomeSourceRaw = incomeSource
        self.incomeTypeRaw = incomeType.rawValue
        self.bankName = bankName
        self.bankAccount = bankAccount
        self.linkedFDId = linkedFDId
        self.linkedFDNameSnapshot = linkedFDNameSnapshot
        self.linkedBankTransactionId = linkedBankTransactionId
        self.linkedFDInterestId = linkedFDInterestId
        self.grossAmount = max(Decimal.zero, grossAmount)
        self.tdsAmount = max(Decimal.zero, tdsAmount)
        self.netAmount = max(Decimal.zero, grossAmount - max(Decimal.zero, tdsAmount))
        self.creditDate = creditDate
        self.financialYear = BankingCalculator.indianFinancialYear(for: creditDate)
        self.idempotencyKey = idempotencyKey
        self.notes = notes
        self.createdAt = createdAt
    }
}
