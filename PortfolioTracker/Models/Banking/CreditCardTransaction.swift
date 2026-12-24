//
//  CreditCardTransaction.swift
//  PortfolioTracker
//

import Foundation
import SwiftData

@Model
final class CreditCardTransaction {
    #Index<CreditCardTransaction>([\.id], [\.transactionDate], [\.linkedBankTransactionId])
    var id: UUID = UUID()
    var creditCard: CreditCard?
    var transactionDate: Date = Date()
    var transactionTypeRaw: String = CreditCardTransactionType.purchase.rawValue
    var amount: Decimal = Decimal.zero
    var merchant: String? = nil
    var txDescription: String = ""
    var isMarkedAsExpense: Bool = false
    var linkedExpenseId: UUID? = nil
    var linkedBankAccountId: UUID? = nil
    var linkedBankTransactionId: UUID? = nil
    var referenceNumber: String? = nil
    var notes: String? = nil
    var createdAt: Date = Date()
    
    var transactionType: CreditCardTransactionType {
        get { CreditCardTransactionType(rawValue: transactionTypeRaw) ?? .purchase }
        set { transactionTypeRaw = newValue.rawValue }
    }
    
    init(
        id: UUID = UUID(),
        creditCard: CreditCard? = nil,
        transactionDate: Date = Date(),
        transactionType: CreditCardTransactionType = .purchase,
        amount: Decimal,
        merchant: String? = nil,
        txDescription: String,
        isMarkedAsExpense: Bool = false,
        linkedExpenseId: UUID? = nil,
        linkedBankAccountId: UUID? = nil,
        linkedBankTransactionId: UUID? = nil,
        referenceNumber: String? = nil,
        notes: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.creditCard = creditCard
        self.transactionDate = transactionDate
        self.transactionTypeRaw = transactionType.rawValue
        self.amount = max(Decimal.zero, amount)
        self.merchant = merchant?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.txDescription = txDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isMarkedAsExpense = isMarkedAsExpense
        self.linkedExpenseId = linkedExpenseId
        self.linkedBankAccountId = linkedBankAccountId
        self.linkedBankTransactionId = linkedBankTransactionId
        self.referenceNumber = referenceNumber?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.createdAt = createdAt
    }
}
