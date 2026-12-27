//
//  BankTransaction.swift
//  PortfolioTracker
//

import Foundation
import SwiftData

@Model
final class BankTransaction {
    #Index<BankTransaction>([\.id], [\.transactionDate], [\.idempotencyKey], [\.transferGroupId], [\.linkedExpenseId], [\.linkedCreditCardTransactionId])
    var id: UUID = UUID()
    var transactionDate: Date = Date()
    var transactionTypeRaw: String = BankTransactionType.deposit.rawValue
    var entrySideRaw: String = LedgerEntrySide.credit.rawValue
    var amount: Decimal = Decimal.zero
    var account: BankAccount?
    var counterpartyAccountId: UUID? = nil
    var transferGroupId: UUID? = nil
    var linkedFDId: UUID? = nil
    var linkedFDNameSnapshot: String? = nil
    var linkedExpenseId: UUID? = nil
    var linkedCreditCardId: UUID? = nil
    var linkedCreditCardTransactionId: UUID? = nil
    var referenceNumber: String? = nil
    var txDescription: String = ""
    var notes: String? = nil
    var idempotencyKey: String? = nil
    var auditLog: String? = nil
    var createdAt: Date = Date()
    
    var transactionType: BankTransactionType {
        get { BankTransactionType(rawValue: transactionTypeRaw) ?? .deposit }
        set { transactionTypeRaw = newValue.rawValue }
    }
    
    var entrySide: LedgerEntrySide {
        get { LedgerEntrySide(rawValue: entrySideRaw) ?? .credit }
        set { entrySideRaw = newValue.rawValue }
    }
    
    var signedAmount: Decimal {
        amount * entrySide.signMultiplier
    }

    var isSalaryCredit: Bool {
        transactionType == .salaryCredit
    }

    var canToggleSalaryStatus: Bool {
        guard entrySide == .credit else { return false }
        guard transferGroupId == nil,
              linkedFDId == nil,
              linkedCreditCardTransactionId == nil,
              transactionType != .openingBalance,
              transactionType != .fdClosure,
              transactionType != .fdInterestPayout,
              transactionType != .fdRenewal,
              !transactionType.isInterestIncome else {
            return false
        }
        return true
    }
    
    init(
        id: UUID = UUID(),
        transactionDate: Date = Date(),
        transactionType: BankTransactionType,
        entrySide: LedgerEntrySide? = nil,
        amount: Decimal,
        account: BankAccount? = nil,
        counterpartyAccountId: UUID? = nil,
        transferGroupId: UUID? = nil,
        linkedFDId: UUID? = nil,
        linkedFDNameSnapshot: String? = nil,
        linkedExpenseId: UUID? = nil,
        linkedCreditCardId: UUID? = nil,
        linkedCreditCardTransactionId: UUID? = nil,
        referenceNumber: String? = nil,
        txDescription: String,
        notes: String? = nil,
        idempotencyKey: String? = nil,
        auditLog: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.transactionDate = transactionDate
        self.transactionTypeRaw = transactionType.rawValue
        self.entrySideRaw = (entrySide ?? transactionType.defaultSide).rawValue
        self.amount = max(Decimal.zero, amount)
        self.account = account
        self.counterpartyAccountId = counterpartyAccountId
        self.transferGroupId = transferGroupId
        self.linkedFDId = linkedFDId
        self.linkedFDNameSnapshot = linkedFDNameSnapshot
        self.linkedExpenseId = linkedExpenseId
        self.linkedCreditCardId = linkedCreditCardId
        self.linkedCreditCardTransactionId = linkedCreditCardTransactionId
        self.referenceNumber = referenceNumber
        self.txDescription = txDescription
        self.notes = notes
        self.idempotencyKey = idempotencyKey
        self.auditLog = auditLog ?? "Created on \(createdAt.formatted(date: .abbreviated, time: .shortened))"
        self.createdAt = createdAt
    }
}
