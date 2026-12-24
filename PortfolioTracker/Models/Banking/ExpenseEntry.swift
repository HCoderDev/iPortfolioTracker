//
//  ExpenseEntry.swift
//  PortfolioTracker
//

import Foundation
import SwiftData

@Model
final class ExpenseEntry {
    #Index<ExpenseEntry>([\.id], [\.expenseDate], [\.linkedBankTransactionId], [\.linkedCreditCardTransactionId])
    var id: UUID = UUID()
    var title: String = ""
    var amount: Decimal = Decimal.zero
    var expenseDate: Date = Date()
    var expenseCategory: ExpenseCategory?
    var paymentSourceRaw: String = ExpensePaymentSource.cashInHand.rawValue
    var sourceLabelSnapshot: String = ""
    var linkedBankAccountId: UUID? = nil
    var linkedBankTransactionId: UUID? = nil
    var linkedCreditCardId: UUID? = nil
    var linkedCreditCardTransactionId: UUID? = nil
    var merchant: String? = nil
    var notes: String? = nil
    var createdAt: Date = Date()
    
    var paymentSource: ExpensePaymentSource {
        get { ExpensePaymentSource(rawValue: paymentSourceRaw) ?? .cashInHand }
        set { paymentSourceRaw = newValue.rawValue }
    }
    
    init(
        id: UUID = UUID(),
        title: String,
        amount: Decimal,
        expenseDate: Date = Date(),
        expenseCategory: ExpenseCategory? = nil,
        paymentSource: ExpensePaymentSource,
        sourceLabelSnapshot: String = "",
        linkedBankAccountId: UUID? = nil,
        linkedBankTransactionId: UUID? = nil,
        linkedCreditCardId: UUID? = nil,
        linkedCreditCardTransactionId: UUID? = nil,
        merchant: String? = nil,
        notes: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.amount = max(Decimal.zero, amount)
        self.expenseDate = expenseDate
        self.expenseCategory = expenseCategory
        self.paymentSourceRaw = paymentSource.rawValue
        self.sourceLabelSnapshot = sourceLabelSnapshot
        self.linkedBankAccountId = linkedBankAccountId
        self.linkedBankTransactionId = linkedBankTransactionId
        self.linkedCreditCardId = linkedCreditCardId
        self.linkedCreditCardTransactionId = linkedCreditCardTransactionId
        self.merchant = merchant?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.createdAt = createdAt
    }
}
