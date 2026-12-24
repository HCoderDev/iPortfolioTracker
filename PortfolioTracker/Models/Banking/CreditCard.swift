//
//  CreditCard.swift
//  PortfolioTracker
//

import Foundation
import SwiftData

@Model
final class CreditCard {
    #Index<CreditCard>([\.id], [\.cardName], [\.statusRaw])
    var id: UUID = UUID()
    var cardName: String = ""
    var lastFourDigits: String? = nil
    var bankAccount: BankAccount?
    var creditLimit: Decimal = Decimal.zero
    var openingOutstanding: Decimal = Decimal.zero
    var openingDate: Date = Date()
    var billingCycleDay: Int = 15
    var paymentDueDay: Int = 5
    var statusRaw: String = CreditCardStatus.active.rawValue
    var notes: String? = nil
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    
    @Relationship(deleteRule: .cascade, inverse: \CreditCardTransaction.creditCard)
    var transactions: [CreditCardTransaction] = []
    
    var status: CreditCardStatus {
        get { CreditCardStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }
    
    var displayTitle: String {
        let bank = bankAccount?.bankName ?? ""
        let suffix = (lastFourDigits?.isEmpty == false) ? " •••• \(lastFourDigits!)" : ""
        return bank.isEmpty ? "\(cardName)\(suffix)" : "\(bank) \(cardName)\(suffix)"
    }
    
    var currentOutstanding: Decimal {
        outstandingBalance(asOf: nil)
    }
    
    func outstandingBalance(asOf date: Date? = nil) -> Decimal {
        var total = Decimal.zero
        if let cutoff = date {
            if openingDate <= cutoff {
                total += openingOutstanding
            }
        } else {
            total += openingOutstanding
        }
        for tx in transactions {
            if let cutoff = date, tx.transactionDate > cutoff { continue }
            total += tx.amount * tx.transactionType.outstandingSign
        }
        return max(Decimal.zero, total).rounded(scale: 2)
    }
    
    var availableCredit: Decimal {
        max(Decimal.zero, creditLimit - currentOutstanding).rounded(scale: 2)
    }
    
    var utilizationPercent: Double {
        guard creditLimit > 0 else { return 0 }
        return min(100.0, max(0.0, (currentOutstanding.doubleValue / creditLimit.doubleValue) * 100.0))
    }
    
    init(
        id: UUID = UUID(),
        cardName: String,
        lastFourDigits: String? = nil,
        bankAccount: BankAccount? = nil,
        creditLimit: Decimal,
        openingOutstanding: Decimal = Decimal.zero,
        openingDate: Date = Date(),
        billingCycleDay: Int = 15,
        paymentDueDay: Int = 5,
        status: CreditCardStatus = .active,
        notes: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.cardName = cardName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.lastFourDigits = lastFourDigits?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.bankAccount = bankAccount
        self.creditLimit = max(Decimal.zero, creditLimit)
        self.openingOutstanding = max(Decimal.zero, openingOutstanding)
        self.openingDate = openingDate
        self.billingCycleDay = min(28, max(1, billingCycleDay))
        self.paymentDueDay = min(28, max(1, paymentDueDay))
        self.statusRaw = status.rawValue
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
